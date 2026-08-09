package schema

// Collapse: the pass between emit and encode that pre-calculates pure
// branches — part of the reason the binary format exists. A node whose
// task is pure (Schema.pure) and whose referenced children all
// fold is evaluated ONCE here, by its own resolve proc, and rebuilt as the
// literal encoding of its value; a conditional whose condition folds picks
// its branch at compile time; everything unreachable afterward vanishes
// from the binary.
//
// Tagged operands make every walk here generic: a node's children are
// exactly its .Node-tagged operands, so no per-kind layout table exists.
//
// A pure branch that deterministically fails — a guard folding to false, a
// division by a folded zero — becomes a compile-time problem: a branch
// that always fails should never ship.

import "core:slice"

import "../engine"

// Marks a picked conditional whose branch is absent (false, no on_fail).
@(private = "file")
NO_TARGET :: max(u32)

collapse :: proc(builder: ^Builder, root: u32, report: ^Report) -> u32 {
	node_count := u32(len(builder.nodes))
	view := engine.Program {
		root     = root,
		nodes    = builder.nodes[:],
		operands = builder.operands[:],
		consts   = builder.consts[:],
		strings  = builder.strings[:],
	}
	// Pure tasks touch neither app nor context, so a bare engine
	// over the original tables evaluates them.
	evaluation := engine.Engine {
		program = &view,
	}

	// Pass one, bottom-up (postorder puts children first): a node folds
	// when its task is pure and every child it references folds.
	foldable := make([]bool, node_count, context.temp_allocator)
	for node, position in builder.nodes {
		if !engine.catalog[node.kind].pure {
			continue
		}
		all_fold := true
		for operand in engine.operands_of(view, node) {
			if engine.operand_tag(operand) != .Node {
				continue
			}
			if !foldable[engine.operand_payload(operand)] {
				all_fold = false
				break
			}
		}
		foldable[position] = all_fold
	}

	// Pass two: a conditional that cannot fold whole but whose condition
	// folds picks its branch now. NO_TARGET as the picked target (a false
	// condition with no on_fail) rebuilds as null.
	picked := make([]bool, node_count, context.temp_allocator)
	picked_target := make([]u32, node_count, context.temp_allocator)
	for node, position in builder.nodes {
		if node.kind != .Conditional || foldable[position] {
			continue
		}
		branches := engine.operands_of(view, node)
		condition := engine.operand_payload(branches[0])
		if !foldable[condition] {
			continue
		}
		condition_value, condition_error := engine.resolve(&evaluation, condition)
		if condition_error != .None {
			report_collapse_failure(report, condition_error)
			return root
		}
		passes, condition_is_toggle := condition_value.(bool)
		if !condition_is_toggle {
			report_collapse_failure(report, .Type_Mismatch)
			return root
		}
		picked[position] = true
		if passes {
			picked_target[position] = engine.operand_payload(branches[1])
		} else {
			picked_target[position] = len(branches) == 3 ? engine.operand_payload(branches[2]) : NO_TARGET
		}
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
			if picked_target[position] != NO_TARGET {
				needed[picked_target[position]] = true
			}
			continue
		}
		for operand in engine.operands_of(view, builder.nodes[position]) {
			if engine.operand_tag(operand) == .Node {
				needed[engine.operand_payload(operand)] = true
			}
		}
	}

	// Pass four: rebuild in the original postorder — fold to a literal,
	// alias to the picked branch, or copy with node-ref operands remapped.
	// Const and text refs stay valid: both pools carry over unchanged.
	rebuilt_nodes := make([dynamic]engine.Node, builder.allocator)
	rebuilt_operands := make([dynamic]u32, builder.allocator)
	remap := make([]u32, node_count, context.temp_allocator)
	rebuilt_provenance := make([dynamic]Provenance, builder.allocator)
	stamping := builder.record
	// The rebuild is a second chance to intern: folding turns whole
	// branches into literals, and the same literal falls out of many
	// different branches. This map is over the rebuilt indices, so it must
	// be its own — the builder's is keyed to the pre-collapse numbering.
	rebuilt_index := make(map[string]u32, context.temp_allocator)

	for node, position in builder.nodes {
		if !needed[position] {
			continue
		}
		if picked[position] {
			if picked_target[position] == NO_TARGET {
				append(&rebuilt_nodes, engine.Node{kind = .Null})
				remap[position] = u32(len(rebuilt_nodes) - 1)
				if stamping {
					append(&rebuilt_provenance, builder.provenance[position])
				}
			} else {
				remap[position] = remap[picked_target[position]]
			}
			continue
		}
		if foldable[position] {
			// Earlier folds may have grown (and reallocated) the interned
			// pools; re-alias them before evaluating over the view.
			view.consts = builder.consts[:]
			view.strings = builder.strings[:]
			value, fold_error := engine.resolve(&evaluation, u32(position))
			if fold_error != .None {
				report_collapse_failure(report, fold_error)
				delete(rebuilt_nodes)
				delete(rebuilt_operands)
				delete(rebuilt_provenance)
				return root
			}
			before := len(rebuilt_nodes)
			remap[position] = emit_literal(&rebuilt_nodes, &rebuilt_operands, &rebuilt_index, builder, value)
			// Provenance follows however many nodes the literal actually
			// added, so interning inside emit_literal keeps the two aligned
			// without any bookkeeping here.
			if stamping {
				for _ in 0 ..< len(rebuilt_nodes) - before {
					append(&rebuilt_provenance, builder.provenance[position])
				}
			}
			continue
		}

		gathered := make([dynamic]u32, 0, node.count, context.temp_allocator)
		for operand in engine.operands_of(view, node) {
			if engine.operand_tag(operand) == .Node {
				append(&gathered, engine.node_operand(remap[engine.operand_payload(operand)]))
			} else {
				append(&gathered, operand)
			}
		}
		// Two nodes that survived collapse may have become identical only
		// now, once their children were remapped onto shared literals.
		key := node_key(node.kind, node.flags, gathered[:])
		if interned, seen := rebuilt_index[key]; seen {
			remap[position] = interned
			continue
		}
		rewritten := node
		rewritten.first = u32(len(rebuilt_operands))
		append(&rebuilt_operands, ..gathered[:])
		append(&rebuilt_nodes, rewritten)
		remap[position] = u32(len(rebuilt_nodes) - 1)
		rebuilt_index[key] = remap[position]
		if stamping {
			append(&rebuilt_provenance, builder.provenance[position])
		}
	}

	delete(builder.nodes)
	delete(builder.operands)
	builder.nodes = rebuilt_nodes
	builder.operands = rebuilt_operands
	if stamping {
		delete(builder.provenance)
		builder.provenance = rebuilt_provenance
	} else {
		delete(rebuilt_provenance)
	}
	return remap[root]
}

// Emits a value as literal nodes — children first, so the postorder
// invariant holds by construction. Strings and consts intern into the
// builder's shared pools; dictionary entries land in sorted key order,
// matching map_field's determinism rule.
@(private = "file")
emit_literal :: proc(
	nodes: ^[dynamic]engine.Node,
	operands: ^[dynamic]u32,
	index: ^map[string]u32,
	builder: ^Builder,
	value: engine.Value,
) -> u32 {
	push_rebuilt :: proc(
		nodes: ^[dynamic]engine.Node,
		operands: ^[dynamic]u32,
		index: ^map[string]u32,
		kind: engine.Kind,
		words: []u32,
	) -> u32 {
		key := node_key(kind, 0, words)
		if interned, seen := index[key]; seen {
			return interned
		}
		first := u32(len(operands))
		append(operands, ..words)
		append(nodes, engine.Node{kind = kind, count = u16(len(words)), first = first})
		pushed := u32(len(nodes) - 1)
		index[key] = pushed
		return pushed
	}

	switch content in value {
	case bool:
		return push_rebuilt(nodes, operands, index, .Toggle, {engine.immediate_operand(content ? 1 : 0)})
	case f64:
		return push_rebuilt(nodes, operands, index, .Number, {number_operand(builder, content)})
	case string:
		return push_rebuilt(nodes, operands, index, .Text, {engine.text_operand(intern(builder, content))})
	case []engine.Value:
		gathered := make([dynamic]u32, 0, len(content), context.temp_allocator)
		for element in content {
			append(&gathered, engine.node_operand(emit_literal(nodes, operands, index, builder, element)))
		}
		return push_rebuilt(nodes, operands, index, .List, gathered[:])
	case map[string]engine.Value:
		names := make([dynamic]string, 0, len(content), context.temp_allocator)
		for name in content {
			append(&names, name)
		}
		slice.sort(names[:])
		pairs := make([dynamic]u32, 0, 2 * len(content), context.temp_allocator)
		for name in names {
			child := emit_literal(nodes, operands, index, builder, content[name])
			append(&pairs, engine.text_operand(intern(builder, name)), engine.node_operand(child))
		}
		return push_rebuilt(nodes, operands, index, .Dictionary, pairs[:])
	}
	return push_rebuilt(nodes, operands, index, .Null, {})
}
