package engine

// Resolution. The engine walks a typechecked program by node index and
// resolves it to a Value, then verifies each task's output before
// handing it to the parent. No proc here panics: every failure path returns
// a Run_Error, and every impure task goes through the App so effects
// stay auditable and mockable.

Run_Error :: enum {
	None,
	Invalid_Node,
	Type_Mismatch,
	Invalid_Output,
	Division_By_Zero,
	Invalid_Range,
	Effect_Failed,
	Missing_Capability, // an impure task ran on a app with a nil proc (or ok = false) for the capability it needs
	Guard_Failed,
	Missing_Context, // a context task ran on an engine with no run context
	Reserved_Key, // context_set on a "$"-prefixed key
	Parse_Failed, // json_parse on unparseable text, with no fallback
	Verification_Failed, // value.verify: the value did not match its schema (see the findings)
	Data_Failed, // a data task was refused: duplicate or unknown identity, wrong value shape, or a malformed uuid
}

// Resolves one node to its value.
//
// The program is a DAG, not a tree — the builder shares structurally
// identical subtrees — but this walks it as a tree, so a node reached
// through several parents would be resolved once per parent. The memo is
// what stops that: a node whose answer is fixed by the run state
// (ATTRIBUTE_RUN_STATE_DETERMINED) is computed once and reused until
// something moves the run state, which invalidate_run_state records.
// Everything else — anything touching the App, the clock, randomness, or
// the findings bag — is resolved every single time it is reached.
resolve :: proc(engine: ^Engine, index: u32) -> (result: Value, error: Run_Error) {
	if index >= u32(len(engine.program.nodes)) {
		return nil, .Invalid_Node
	}
	memoizable :=
		int(index) < len(engine.memo_filled) && node_is_run_state_determined(engine.program^, index)
	if memoizable && engine.memo_filled[index] && engine.memo_epoch[index] == engine.run_state_epoch {
		return engine.memo[index], .None
	}
	node := engine.program.nodes[index]
	if u8(node.kind) > u8(max(Kind)) {
		return nil, .Invalid_Node
	}
	runtime_rules := catalog[node.kind]
	if runtime_rules.resolve == nil || runtime_rules.verify == nil {
		// .Invalid, or a kind no task has registered for.
		return nil, .Invalid_Node
	}
	result, error = runtime_rules.resolve(engine, node)
	if error != .None {
		if engine.failed_node == NO_FAILED_NODE {
			engine.failed_node = index
		}
		return nil, error
	}
	// verify guards answers that came from outside the engine. When the
	// task is pure the answer came from the engine itself, and typecheck
	// already settled its shape at load time — so there is nothing left for
	// verify to discover. See Node_Attribute.
	if !node_verify_elidable(engine.program^, index) {
		verify_error := runtime_rules.verify(engine, node, result)
		if verify_error != .None {
			if engine.failed_node == NO_FAILED_NODE {
				engine.failed_node = index
			}
			return nil, verify_error
		}
	}
	// The epoch is read after resolving, not before: resolving this node may
	// itself have moved the run state, and the value belongs to the state it
	// ended in.
	if memoizable {
		engine.memo[index] = result
		engine.memo_epoch[index] = engine.run_state_epoch
		engine.memo_filled[index] = true
	}
	return result, .None
}

// --- shared helpers for task resolve procs ---

// The node's operand slice, bounds-checked against the pool. Run-time
// counterpart of operands_of, which owns the one definition of what a
// node's operands are; this only turns an escaping range into a Run_Error
// instead of a nil.
operands :: proc(engine: ^Engine, node: Node) -> (pool_slice: []u32, error: Run_Error) {
	if u64(node.first) + u64(node.count) > u64(len(engine.program.operands)) {
		return nil, .Invalid_Node
	}
	return operands_of(engine.program^, node), .None
}

// Resolves a node-ref operand to its value.
resolve_operand :: proc(engine: ^Engine, operand: u32) -> (result: Value, error: Run_Error) {
	if operand_tag(operand) != .Node {
		return nil, .Invalid_Node
	}
	return resolve(engine, operand_payload(operand))
}

// Resolves a node-ref operand and requires a number.
resolve_number_operand :: proc(engine: ^Engine, operand: u32) -> (number: f64, error: Run_Error) {
	value := resolve_operand(engine, operand) or_return
	number_value, is_number := value.(f64)
	if !is_number {
		return 0, .Type_Mismatch
	}
	return number_value, .None
}

// Resolves a node-ref operand and requires a toggle.
resolve_boolean_operand :: proc(engine: ^Engine, operand: u32) -> (condition: bool, error: Run_Error) {
	value := resolve_operand(engine, operand) or_return
	boolean_value, is_toggle := value.(bool)
	if !is_toggle {
		return false, .Type_Mismatch
	}
	return boolean_value, .None
}

// Resolves a node-ref operand and requires text.
resolve_string_operand :: proc(engine: ^Engine, operand: u32) -> (text: string, error: Run_Error) {
	value := resolve_operand(engine, operand) or_return
	string_value, is_text := value.(string)
	if !is_text {
		return "", .Type_Mismatch
	}
	return string_value, .None
}

// A number-carrying operand's value: the const pool entry for a const
// ref, the payload itself for an immediate.
operand_number :: proc(engine: ^Engine, operand: u32) -> (number: f64, error: Run_Error) {
	payload := operand_payload(operand)
	#partial switch operand_tag(operand) {
	case .Const:
		if payload >= u32(len(engine.program.consts)) {
			return 0, .Invalid_Node
		}
		return engine.program.consts[payload], .None
	case .Immediate:
		return f64(payload), .None
	}
	return 0, .Invalid_Node
}

// A text-ref operand's string.
operand_text :: proc(engine: ^Engine, operand: u32) -> (text: string, error: Run_Error) {
	if operand_tag(operand) != .Text {
		return "", .Invalid_Node
	}
	index := operand_payload(operand)
	if index >= u32(len(engine.program.strings)) {
		return "", .Invalid_Node
	}
	return engine.program.strings[index], .None
}
