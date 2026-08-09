package engine

// Load-time typecheck. typecheck establishes every structural and typing
// invariant of a program: sections consistent, every operand's tag and
// index valid, node refs strictly before their parents, and every node's
// inputs matching what its children output. Programs from untrusted bytes
// always pass through this before the engine will run them; the compiler
// also asserts it on everything it emits, and encode refuses a program
// that fails it.

Load_Error :: enum {
	None,
	Truncated,
	Trailing_Data,
	Bad_Magic,
	Bad_Version,
	Empty_Program,
	Invalid_Kind,
	Invalid_Root,
	Invalid_Child,
	Invalid_Operand,
	Invalid_String,
	Invalid_Level,
	Invalid_Toggle,
	Invalid_Pattern,
	Type_Error,
}

typecheck :: proc(program: Program) -> Load_Error {
	node_count := u32(len(program.nodes))
	if node_count == 0 {
		return .Empty_Program
	}
	if program.root >= node_count {
		return .Invalid_Root
	}

	// One forward pass. The generic structural invariants first — operand
	// range in the pool, every tag's index in range, node refs strictly
	// below their parent — then the component's own rule, which types the
	// node. Postorder means children are already typed when their parent
	// is reached.
	types := make([]Type, node_count, context.temp_allocator)
	defer delete(types, context.temp_allocator)

	for node, position in program.nodes {
		if u8(node.kind) > u8(max(Kind)) {
			return .Invalid_Kind
		}
		if u64(node.first) + u64(node.count) > u64(len(program.operands)) {
			return .Invalid_Operand
		}
		for operand in operands_of(program, node) {
			payload := operand_payload(operand)
			switch operand_tag(operand) {
			case .Node:
				if payload >= u32(position) {
					return .Invalid_Child
				}
			case .Const:
				if payload >= u32(len(program.consts)) {
					return .Invalid_Operand
				}
			case .Text:
				if payload >= u32(len(program.strings)) {
					return .Invalid_String
				}
			case .Immediate:
			}
		}
		runtime_rules := catalog[node.kind]
		if runtime_rules.typecheck == nil {
			// .Invalid, or a kind no component has registered for.
			return .Invalid_Kind
		}
		runtime_rules.typecheck(program, node, u32(position), types) or_return
	}

	return .None
}

// --- shared typing-rule helpers for component typecheck procs ---
//
// The generic pass above has already bounds-checked every operand, so the
// helpers only enforce each position's contract: how many operands, which
// tag where, and what type the referenced child outputs.

// The node's operands, required to number exactly `count`.
expect_operands :: proc(program: Program, node: Node, count: u16) -> (operands: []u32, error: Load_Error) {
	if node.count != count {
		return nil, .Invalid_Operand
	}
	return operands_of(program, node), .None
}

// The operand must be a node ref; returns the referenced index.
node_ref :: proc(operand: u32) -> (index: u32, error: Load_Error) {
	if operand_tag(operand) != .Node {
		return 0, .Invalid_Operand
	}
	return operand_payload(operand), .None
}

// The operand must be a text ref; returns the string-table index.
text_ref :: proc(operand: u32) -> (index: u32, error: Load_Error) {
	if operand_tag(operand) != .Text {
		return 0, .Invalid_Operand
	}
	return operand_payload(operand), .None
}

// The operand must be an immediate; returns the payload.
immediate :: proc(operand: u32) -> (value: u32, error: Load_Error) {
	if operand_tag(operand) != .Immediate {
		return 0, .Invalid_Operand
	}
	return operand_payload(operand), .None
}

// A fixed run of node-ref operands, each output-acceptable as `wanted`.
@(private)
typecheck_typed_refs :: proc(program: Program, node: Node, count: u16, wanted: Type_Kind, types: []Type) -> Load_Error {
	operands := expect_operands(program, node, count) or_return
	for operand in operands {
		child := node_ref(operand) or_return
		if !acceptable(types[child], wanted) {
			return .Type_Error
		}
	}
	return .None
}

// Both operand nodes must output numbers.
typecheck_number_operands :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 2, .Number, types)
}

// Both operand nodes must output text.
typecheck_string_operands :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 2, .Text, types)
}

// One node-ref operand; any output type is welcome.
typecheck_any_operand :: proc(program: Program, node: Node) -> Load_Error {
	operands := expect_operands(program, node, 1) or_return
	_ = node_ref(operands[0]) or_return
	return .None
}

// One node-ref operand outputting a number.
typecheck_number_operand :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 1, .Number, types)
}

// Three node-ref operands outputting numbers. Used by the range guards
// (between, between_or_equal).
typecheck_number_operand_trio :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 3, .Number, types)
}

// Every operand must be a node ref outputting a toggle. Used by the
// condition-list components (all, some, none).
typecheck_boolean_children :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, node.count, .Toggle, types)
}

// One node-ref operand outputting text.
typecheck_string_operand :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 1, .Text, types)
}

// A text-producing node ref, then optionally one more node ref of any
// output. Used by the key-plus-fallback components (context_get,
// json_parse) and context_set.
typecheck_string_operand_with_optional :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	if node.count != 1 && node.count != 2 {
		return .Invalid_Operand
	}
	operands := operands_of(program, node)
	key := node_ref(operands[0]) or_return
	if !acceptable(types[key], .Text) {
		return .Type_Error
	}
	if node.count == 2 {
		_ = node_ref(operands[1]) or_return
	}
	return .None
}

// Three node-ref operands outputting text.
typecheck_string_operand_trio :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	return typecheck_typed_refs(program, node, 3, .Text, types)
}

// A load-time operand check passes when the child's type matches or is
// .Any — dynamic values are re-checked at run time by the resolve helpers.
@(private)
acceptable :: proc(type: Type, wanted: Type_Kind) -> bool {
	return type.kind == wanted || type.kind == .Any
}
