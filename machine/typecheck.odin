package machine

// Load-time typecheck. typecheck establishes every structural and typing
// invariant of a program: indices in bounds, children strictly before
// parents, and every node's inputs matching what its children output.
// Programs from untrusted bytes always pass through this before the machine
// will run them; the compiler also asserts it on everything it emits.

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
	Invalid_List,
	Invalid_String,
	Invalid_Level,
	Invalid_Boolean,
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

	// Postorder means children are already typed when we reach their parent.
	types := make([]Type, node_count, context.temp_allocator)
	defer delete(types, context.temp_allocator)

	for node, position in program.nodes {
		if u8(node.kind) > u8(max(Kind)) {
			return .Invalid_Kind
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

// Both operand nodes must precede this one and output numbers.
typecheck_number_operands :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .Number) || !acceptable(types[node.b], .Number) {
		return .Type_Error
	}
	return .None
}

// Both operand nodes must precede this one and output strings.
typecheck_string_operands :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .String) || !acceptable(types[node.b], .String) {
		return .Type_Error
	}
	return .None
}

// The examined node must precede this one; any output type is welcome.
typecheck_any_operand :: proc(node: Node, index: u32) -> Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	return .None
}

// The single operand node must precede this one and output a number.
typecheck_number_operand :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .Number) {
		return .Type_Error
	}
	return .None
}

// All three operand nodes must precede this one and output numbers. Used by
// the range guards (between, between_or_equal).
typecheck_number_operand_trio :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .Number) || !acceptable(types[node.b], .Number) || !acceptable(types[node.c], .Number) {
		return .Type_Error
	}
	return .None
}

// Every child in the node's pool slice must precede this one and output a
// boolean. Used by the condition-list components (all, some, none).
typecheck_boolean_children :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	if u64(node.a) + u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	for child in program.children[node.a:node.a + node.b] {
		if child >= index {
			return .Invalid_Child
		}
		if !acceptable(types[child], .Boolean) {
			return .Type_Error
		}
	}
	return .None
}

// The single operand node must precede this one and output a string.
typecheck_string_operand :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .String) {
		return .Type_Error
	}
	return .None
}

// a = required string-producing node, b = optional node (NIL_INDEX allowed).
// Used by the key-plus-fallback components (context_get, json_parse) and,
// with its own b check, context_set.
typecheck_string_operand_with_optional :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	typecheck_string_operand(node, index, types) or_return
	if node.b != NIL_INDEX && node.b >= index {
		return .Invalid_Child
	}
	return .None
}

// All three operand nodes must precede this one and output strings.
typecheck_string_operand_trio :: proc(node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .String) || !acceptable(types[node.b], .String) || !acceptable(types[node.c], .String) {
		return .Type_Error
	}
	return .None
}

// A load-time operand check passes when the child's type matches or is
// .Any — dynamic values are re-checked at run time by the resolve helpers.
@(private)
acceptable :: proc(type: Type, wanted: Type_Kind) -> bool {
	return type.kind == wanted || type.kind == .Any
}
