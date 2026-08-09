package tests

// Typecheck and runtime tests: the machine must reject corrupted, truncated,
// or ill-typed programs at load time, and fail with errors — never crash —
// at run time. These live outside the machine package because typecheck
// needs the component catalog, which the components package registers.

import "core:slice"
import "core:testing"

import "../components"
import "../machine"

// Importing components registers the catalogs; nothing here calls it.
_ :: components

// greater(number(10), number(5)) — hand-built, postorder.
@(private = "file")
sample_program :: proc() -> machine.Program {
	nodes := make([]machine.Node, 3)
	nodes[0] = {kind = .Number, value = 10}
	nodes[1] = {kind = .Number, value = 5}
	nodes[2] = {kind = .Greater, a = 0, b = 1}
	return {root = 2, nodes = nodes, children = make([]u32, 0), strings = make([]string, 0)}
}

@(test)
encode_load_round_trips :: proc(test: ^testing.T) {
	original := sample_program()
	defer machine.destroy(&original)

	binary := machine.encode(original)
	defer delete(binary)

	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None)
	defer machine.destroy(&loaded)

	binary_again := machine.encode(loaded)
	defer delete(binary_again)
	testing.expect(test, slice.equal(binary, binary_again), "re-encoding a loaded program must be byte-identical")

	value, run_error := machine.run(&loaded, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

@(test)
load_rejects_bad_magic :: proc(test: ^testing.T) {
	program := sample_program()
	defer machine.destroy(&program)
	binary := machine.encode(program)
	defer delete(binary)

	binary[0] = 'X'
	_, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.Bad_Magic)
}

@(test)
load_rejects_bad_version :: proc(test: ^testing.T) {
	program := sample_program()
	defer machine.destroy(&program)
	binary := machine.encode(program)
	defer delete(binary)

	binary[4] = 99
	_, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.Bad_Version)
}

@(test)
load_rejects_truncated_data :: proc(test: ^testing.T) {
	program := sample_program()
	defer machine.destroy(&program)
	binary := machine.encode(program)
	defer delete(binary)

	_, load_error := machine.load(binary[:len(binary) - 4])
	testing.expect_value(test, load_error, machine.Load_Error.Truncated)
}

@(test)
load_rejects_trailing_data :: proc(test: ^testing.T) {
	program := sample_program()
	defer machine.destroy(&program)
	binary := machine.encode(program)
	defer delete(binary)

	extended := make([dynamic]u8)
	defer delete(extended)
	append(&extended, ..binary)
	append(&extended, 0)

	_, load_error := machine.load(extended[:])
	testing.expect_value(test, load_error, machine.Load_Error.Trailing_Data)
}

@(test)
typecheck_rejects_forward_child_reference :: proc(test: ^testing.T) {
	// A child index >= its parent's index would allow cycles; typecheck must
	// refuse it even when the index is in bounds.
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Greater, a = 0, b = 2} // refers forward to node 2
	nodes[2] = {kind = .Number, value = 2}

	program := machine.Program{root = 1, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Child)
}

@(test)
typecheck_rejects_ill_typed_program :: proc(test: ^testing.T) {
	// conditional whose condition is a number, not a truth.
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Noop}
	nodes[2] = {kind = .Conditional, a = 0, b = 1, c = machine.NIL_INDEX}

	program := machine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Type_Error)
}

@(test)
typecheck_rejects_root_out_of_range :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Noop}

	program := machine.Program{root = 5, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Root)
}

@(test)
typecheck_rejects_bad_string_index :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .String, a = 3} // no strings exist

	program := machine.Program{root = 0, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_String)
}

@(test)
run_reports_division_by_zero :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 10}
	nodes[1] = {kind = .Number, value = 0}
	nodes[2] = {kind = .Quotient, a = 0, b = 1}

	program := machine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)

	_, run_error := machine.run(&program, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.Division_By_Zero)
}

@(test)
run_rejects_lying_random_host :: proc(test: ^testing.T) {
	// The machine must verify the host's answer lies inside the requested
	// range — a host returning 999 for random(1, 6) is a failed effect.
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Number, value = 6}
	nodes[2] = {kind = .Random, a = 0, b = 1}

	program := machine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)

	lying_host := machine.Host {
		random = proc(user: rawptr, minimum, maximum: f64) -> (f64, bool) {
			return 999, true
		},
	}
	_, run_error := machine.run(&program, lying_host)
	testing.expect_value(test, run_error, machine.Run_Error.Effect_Failed)
}

@(test)
run_rejects_inverted_random_range :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 6}
	nodes[1] = {kind = .Number, value = 1}
	nodes[2] = {kind = .Random, a = 0, b = 1}

	program := machine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)

	_, run_error := machine.run(&program, machine.default_host())
	testing.expect_value(test, run_error, machine.Run_Error.Invalid_Range)
}

@(test)
run_reports_missing_effect :: proc(test: ^testing.T) {
	// A program that logs, run against a host with no log capability: the
	// machine must fail the effect, not crash.
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "hello"
	nodes := make([]machine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Log, a = 0, b = u32(machine.Log_Level.Info)}

	program := machine.Program{root = 0, nodes = nodes, strings = string_table}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)

	// A zero host has no log proc.
	_, run_error := machine.run(&program, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.Effect_Failed)
}

@(test)
typecheck_rejects_invalid_boolean_encoding :: proc(test: ^testing.T) {
	// A boolean node must hold exactly 0 or 1.
	nodes := make([]machine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 7}

	program := machine.Program{root = 0, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Boolean)
}

@(test)
typecheck_rejects_object_with_bad_key_index :: proc(test: ^testing.T) {
	// object entry pairs are (key string index, child index); a key index
	// outside the string table must be refused.
	nodes := make([]machine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Object, a = 0, b = 1}
	children := []u32{9, 0} // key string index 9, but no strings exist
	program := machine.Program{root = 1, nodes = nodes, children = children}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_String)
}

@(test)
composite_values_round_trip_through_the_binary :: proc(test: ^testing.T) {
	// array [number(1), boolean(true)] — hand-built, postorder.
	string_table := make([]string, 0)
	defer delete(string_table)
	nodes := make([]machine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Boolean, a = 1}
	nodes[2] = {kind = .Array, a = 0, b = 2}
	children := []u32{0, 1}
	original := machine.Program{root = 2, nodes = nodes, children = children, strings = string_table}
	testing.expect_value(test, machine.typecheck(original), machine.Load_Error.None)

	binary := machine.encode(original)
	defer delete(binary)
	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None)
	defer machine.destroy(&loaded)

	value, run_error := machine.run(&loaded, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expectf(
		test,
		machine.equal_values(value, []machine.Value{1.0, true}),
		"expected [1, true], got %v",
		value,
	)
}

@(test)
verify_output_checks_value_shapes :: proc(test: ^testing.T) {
	testing.expect_value(test, machine.verify_output(nil, .Null), machine.Run_Error.None)
	testing.expect_value(test, machine.verify_output(true, .Boolean), machine.Run_Error.None)
	testing.expect_value(test, machine.verify_output(1.5, .Number), machine.Run_Error.None)
	testing.expect_value(test, machine.verify_output("hi", .String), machine.Run_Error.None)
	testing.expect_value(test, machine.verify_output(nil, .Any), machine.Run_Error.None)
	testing.expect_value(test, machine.verify_output(true, .Number), machine.Run_Error.Invalid_Output)
	testing.expect_value(test, machine.verify_output(nil, .Boolean), machine.Run_Error.Invalid_Output)
}

@(test)
typecheck_rejects_guard_with_bad_message_index :: proc(test: ^testing.T) {
	// guard's message must point into the string table.
	nodes := make([]machine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 1}
	nodes[1] = {kind = .Guard, a = 0, b = 4} // no strings exist

	program := machine.Program{root = 1, nodes = nodes}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_String)
}

@(test)
typecheck_rejects_matches_with_invalid_pattern :: proc(test: ^testing.T) {
	// A binary carrying a pattern that does not compile must be refused at
	// load time, not discovered mid-run.
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "(unclosed"
	nodes := make([]machine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .String, a = 0}
	nodes[1] = {kind = .Matches, a = 0, b = 0}

	program := machine.Program{root = 1, nodes = nodes, strings = string_table}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Pattern)
}

@(test)
a_failed_guard_records_its_message_on_the_machine :: proc(test: ^testing.T) {
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "health must stay positive"
	nodes := make([]machine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 0} // false
	nodes[1] = {kind = .Guard, a = 0, b = 0}

	program := machine.Program{root = 1, nodes = nodes, strings = string_table}
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)

	running_machine := machine.Machine {
		program = &program,
	}
	_, run_error := machine.run(&running_machine)
	testing.expect_value(test, run_error, machine.Run_Error.Guard_Failed)
	testing.expect_value(test, running_machine.failed_guard_message, "health must stay positive")
}

@(test)
format_version_is_three :: proc(test: ^testing.T) {
	testing.expect_value(test, machine.FORMAT_VERSION, u16(3))
}

@(test)
typecheck_rejects_unregistered_kind :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 1)
	nodes[0] = {kind = .Invalid} // no runtime is ever registered for .Invalid
	program := machine.Program{root = 0, nodes = nodes, children = make([]u32, 0), strings = make([]string, 0)}
	defer machine.destroy(&program)
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Kind)
}
