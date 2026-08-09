package machine

// Run-time output verification. After a component resolves, its verify proc
// checks the value it actually produced against the output it declared —
// validate guards a component's inputs, verify guards its outputs. This
// matters most where the output can be unexpected: every impure component's
// answer comes from the host, and the machine never trusts it unchecked.

// The output verification most components need: does the value's run-time
// shape match the declared output kind? .Any accepts every value.
verify_output :: proc(result: Value, expected: Type_Kind) -> Run_Error {
	if expected == .Any {
		return .None
	}
	actual: Type_Kind
	switch _ in result {
	case bool:
		actual = .Boolean
	case f64:
		actual = .Number
	case string:
		actual = .String
	case []Value:
		actual = .Array
	case map[string]Value:
		actual = .Object
	case:
		actual = .Null
	}
	if actual != expected {
		return .Invalid_Output
	}
	return .None
}
