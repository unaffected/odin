package engine

// Resolution. The engine walks a typechecked program by node index and
// resolves it to a Value, then verifies each component's output before
// handing it to the parent. No proc here panics: every failure path returns
// a Run_Error, and every impure component goes through the Host so effects
// stay auditable and mockable.

Run_Error :: enum {
	None,
	Invalid_Node,
	Type_Mismatch,
	Invalid_Output,
	Division_By_Zero,
	Invalid_Range,
	Effect_Failed,
	Guard_Failed,
	Missing_Context, // a context component ran on a engine with no run context
	Reserved_Key, // context_set on a "$"-prefixed key
	Parse_Failed, // json_parse on unparseable text, with no fallback
}

resolve :: proc(engine: ^Engine, index: u32) -> (result: Value, error: Run_Error) {
	if index >= u32(len(engine.program.nodes)) {
		return nil, .Invalid_Node
	}
	node := engine.program.nodes[index]
	if u8(node.kind) > u8(max(Kind)) {
		return nil, .Invalid_Node
	}
	runtime_rules := catalog[node.kind]
	if runtime_rules.resolve == nil || runtime_rules.verify == nil {
		// .Invalid, or a kind no component has registered for.
		return nil, .Invalid_Node
	}
	result = runtime_rules.resolve(engine, node) or_return
	runtime_rules.verify(engine, node, result) or_return
	return result, .None
}

// --- shared helpers for component resolve procs ---

// The node's slice of the child-index pool (all/some/none/sequence/array).
children_of :: proc(engine: ^Engine, node: Node) -> (children: []u32, error: Run_Error) {
	if u64(node.a) + u64(node.b) > u64(len(engine.program.children)) {
		return nil, .Invalid_Node
	}
	return engine.program.children[node.a:node.a + node.b], .None
}

// The node's slice of key/child pairs in the pool (object).
entries_of :: proc(engine: ^Engine, node: Node) -> (pairs: []u32, error: Run_Error) {
	if u64(node.a) + 2 * u64(node.b) > u64(len(engine.program.children)) {
		return nil, .Invalid_Node
	}
	return engine.program.children[node.a:node.a + 2 * node.b], .None
}

// Resolves the node at index and requires a number.
resolve_number_operand :: proc(engine: ^Engine, index: u32) -> (number: f64, error: Run_Error) {
	value := resolve(engine, index) or_return
	number_value, is_number := value.(f64)
	if !is_number {
		return 0, .Type_Mismatch
	}
	return number_value, .None
}

// Resolves the node at index and requires a boolean.
resolve_boolean_operand :: proc(engine: ^Engine, index: u32) -> (condition: bool, error: Run_Error) {
	value := resolve(engine, index) or_return
	boolean_value, is_boolean := value.(bool)
	if !is_boolean {
		return false, .Type_Mismatch
	}
	return boolean_value, .None
}

// Resolves the node at index and requires a string.
resolve_string_operand :: proc(engine: ^Engine, index: u32) -> (text: string, error: Run_Error) {
	value := resolve(engine, index) or_return
	string_value, is_string := value.(string)
	if !is_string {
		return "", .Type_Mismatch
	}
	return string_value, .None
}
