package schema

// Collapse: the pass between emit and encode that pre-calculates pure
// branches — part of the reason the binary format exists. A node whose
// component is pure (Schema.pure) and whose referenced children all
// fold is evaluated ONCE here, by its own resolve proc, and rebuilt as the
// literal encoding of its value; a conditional whose condition folds picks
// its branch at compile time; everything unreachable afterward vanishes
// from the binary.
//
// A pure branch that deterministically fails — a guard folding to false, a
// division by a folded zero — becomes a compile-time problem: a branch
// that always fails should never ship.

import "core:slice"

import "../engine"

collapse :: proc(builder: ^Builder, root: u32, report: ^Report) -> u32 {
	node_count := u32(len(builder.nodes))
	view := engine.Program {
		root     = root,
		nodes    = builder.nodes[:],
		children = builder.children[:],
		strings  = builder.strings[:],
	}
	// Pure components touch neither host nor context, so a bare engine
	// over the original tables evaluates them.
	evaluation := engine.Engine {
		program = &view,
	}

	// Pass one, bottom-up (postorder puts children first): a node folds
	// when its component is pure and every child it references folds.
	foldable := make([]bool, node_count, context.temp_allocator)
	for node, position in builder.nodes {
		if !engine.catalog[node.kind].pure {
			continue
		}
		all_fold := true
		for child in references_of(view, node) {
			if !foldable[child] {
				all_fold = false
				break
			}
		}
		foldable[position] = all_fold
	}

	// Pass two: a conditional that cannot fold whole but whose condition
	// folds picks its branch now. NIL_INDEX as the picked target (a false
	// condition with no on_fail) rebuilds as null.
	picked := make([]bool, node_count, context.temp_allocator)
	picked_target := make([]u32, node_count, context.temp_allocator)
	for node, position in builder.nodes {
		if node.kind != .Conditional || foldable[position] || !foldable[node.a] {
			continue
		}
		condition, condition_error := engine.resolve(&evaluation, node.a)
		if condition_error != .None {
			report_collapse_failure(report, condition_error)
			return root
		}
		passes, condition_is_toggle := condition.(bool)
		if !condition_is_toggle {
			report_collapse_failure(report, .Type_Mismatch)
			return root
		}
		picked[position] = true
		picked_target[position] = passes ? node.b : node.c
	}

	// Pass three, top-down: which nodes survive. A folded node's children
	// vanish into its literal; a picked conditional keeps only its branch.
	needed := make([]bool, node_count, context.temp_allocator)
	needed[root] = true
	for position := int(node_count) - 1; position >= 0; position -= 1 {
		if !needed[position] || foldable[position] {
			continue
		}
		if picked[position] {
			if picked_target[position] != engine.NIL_INDEX {
				needed[picked_target[position]] = true
			}
			continue
		}
		for child in references_of(view, builder.nodes[position]) {
			needed[child] = true
		}
	}

	// Pass four: rebuild in the original postorder — fold to a literal,
	// alias to the picked branch, or copy with references remapped.
	rebuilt_nodes := make([dynamic]engine.Node, builder.allocator)
	rebuilt_children := make([dynamic]u32, builder.allocator)
	remap := make([]u32, node_count, context.temp_allocator)

	for node, position in builder.nodes {
		if !needed[position] {
			continue
		}
		if picked[position] {
			if picked_target[position] == engine.NIL_INDEX {
				append(&rebuilt_nodes, engine.Node{kind = .Null})
				remap[position] = u32(len(rebuilt_nodes) - 1)
			} else {
				remap[position] = remap[picked_target[position]]
			}
			continue
		}
		if foldable[position] {
			value, fold_error := engine.resolve(&evaluation, u32(position))
			if fold_error != .None {
				report_collapse_failure(report, fold_error)
				delete(rebuilt_nodes)
				delete(rebuilt_children)
				return root
			}
			remap[position] = emit_literal(&rebuilt_nodes, &rebuilt_children, builder, value)
			continue
		}

		rewritten := node
		switch engine.reference_layouts[node.kind] {
		case .Leaf:
		case .One:
			rewritten.a = remap[node.a]
		case .Two:
			rewritten.a = remap[node.a]
			rewritten.b = remap[node.b]
		case .Three:
			rewritten.a = remap[node.a]
			rewritten.b = remap[node.b]
			rewritten.c = remap[node.c]
		case .One_Optional:
			rewritten.a = remap[node.a]
			if node.b != engine.NIL_INDEX {
				rewritten.b = remap[node.b]
			}
		case .Two_Optional:
			rewritten.a = remap[node.a]
			rewritten.b = remap[node.b]
			if node.c != engine.NIL_INDEX {
				rewritten.c = remap[node.c]
			}
		case .Pool:
			gathered := make([dynamic]u32, 0, node.b, context.temp_allocator)
			for child in view.children[node.a:node.a + node.b] {
				append(&gathered, remap[child])
			}
			rewritten.a = u32(len(rebuilt_children))
			append(&rebuilt_children, ..gathered[:])
		case .Pair_Pool:
			gathered := make([dynamic]u32, 0, 2 * node.b, context.temp_allocator)
			for pair_position in 0 ..< node.b {
				name := view.children[node.a + 2 * pair_position]
				child := view.children[node.a + 2 * pair_position + 1]
				append(&gathered, name, remap[child])
			}
			rewritten.a = u32(len(rebuilt_children))
			append(&rebuilt_children, ..gathered[:])
		}
		append(&rebuilt_nodes, rewritten)
		remap[position] = u32(len(rebuilt_nodes) - 1)
	}

	delete(builder.nodes)
	delete(builder.children)
	builder.nodes = rebuilt_nodes
	builder.children = rebuilt_children
	return remap[root]
}

// The child-node indices a node references, per its layout. Pair pools
// interleave string indices, so those gather into a temp slice.
@(private = "file")
references_of :: proc(program: engine.Program, node: engine.Node) -> []u32 {
	switch engine.reference_layouts[node.kind] {
	case .Leaf:
		return nil
	case .One:
		references := make([]u32, 1, context.temp_allocator)
		references[0] = node.a
		return references
	case .Two:
		references := make([]u32, 2, context.temp_allocator)
		references[0] = node.a
		references[1] = node.b
		return references
	case .Three:
		references := make([]u32, 3, context.temp_allocator)
		references[0] = node.a
		references[1] = node.b
		references[2] = node.c
		return references
	case .One_Optional:
		count := node.b == engine.NIL_INDEX ? 1 : 2
		references := make([]u32, count, context.temp_allocator)
		references[0] = node.a
		if count == 2 {
			references[1] = node.b
		}
		return references
	case .Two_Optional:
		count := node.c == engine.NIL_INDEX ? 2 : 3
		references := make([]u32, count, context.temp_allocator)
		references[0] = node.a
		references[1] = node.b
		if count == 3 {
			references[2] = node.c
		}
		return references
	case .Pool:
		return program.children[node.a:node.a + node.b]
	case .Pair_Pool:
		references := make([]u32, node.b, context.temp_allocator)
		for pair_position in 0 ..< node.b {
			references[pair_position] = program.children[node.a + 2 * pair_position + 1]
		}
		return references
	}
	return nil
}

// Emits a value as literal nodes — children first, so the postorder
// invariant holds by construction. Strings intern into the builder's
// shared table; dictionary entries land in sorted key order, matching
// map_field's determinism rule.
@(private = "file")
emit_literal :: proc(nodes: ^[dynamic]engine.Node, children: ^[dynamic]u32, builder: ^Builder, value: engine.Value) -> u32 {
	switch content in value {
	case bool:
		append(nodes, engine.Node{kind = .Toggle, a = content ? 1 : 0})
	case f64:
		append(nodes, engine.Node{kind = .Number, value = content})
	case string:
		append(nodes, engine.Node{kind = .Text, a = intern(builder, content)})
	case []engine.Value:
		gathered := make([dynamic]u32, 0, len(content), context.temp_allocator)
		for element in content {
			append(&gathered, emit_literal(nodes, children, builder, element))
		}
		offset := u32(len(children))
		append(children, ..gathered[:])
		append(nodes, engine.Node{kind = .List, a = offset, b = u32(len(content))})
	case map[string]engine.Value:
		names := make([dynamic]string, 0, len(content), context.temp_allocator)
		for name in content {
			append(&names, name)
		}
		slice.sort(names[:])
		pairs := make([dynamic]u32, 0, 2 * len(content), context.temp_allocator)
		for name in names {
			child := emit_literal(nodes, children, builder, content[name])
			append(&pairs, intern(builder, name), child)
		}
		offset := u32(len(children))
		append(children, ..pairs[:])
		append(nodes, engine.Node{kind = .Dictionary, a = offset, b = u32(len(names))})
	case:
		append(nodes, engine.Node{kind = .Null})
	}
	return u32(len(nodes) - 1)
}
