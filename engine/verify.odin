package engine

// Run-time output verification. After a task resolves, its verify proc
// checks the value it actually produced against the output it declared —
// validate guards a task's inputs, verify guards its outputs. This
// matters most where the output can be unexpected: every impure task's
// answer comes from the host, and the engine never trusts it unchecked.

// The output verification most tasks need: does the value's run-time
// shape match the declared output kind? .Any accepts every value.
verify_output :: proc(result: Value, expected: Type_Kind) -> Run_Error {
	if expected == .Any {
		return .None
	}
	if kind_of_value(result) != expected {
		return .Invalid_Output
	}
	return .None
}
