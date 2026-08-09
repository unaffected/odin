package tests

// Typecheck and runtime tests: the engine must reject corrupted, truncated,
// or ill-typed programs at load time, and fail with errors — never crash —
// at run time. These live outside the engine package because typecheck
// needs the component catalog, which the components package registers.

import "core:slice"
import "core:testing"

import "../components"
import "../engine"

// Importing components registers the catalogs; nothing here calls it.
_ :: components

// greater(number(10), number(5)) — hand-built, postorder.
@(private = "file")
sample_program :: proc() -> engine.Program {
	nodes := make([]engine.Node, 3)
	nodes[0] = {kind = .Number, value = 10}
	nodes[1] = {kind = .Number, value = 5}
	nodes[2] = {kind = .Greater, a = 0, b = 1}
	return {root = 2, nodes = nodes, children = make([]u32, 0), strings = make([]string, 0)}
}

@(test)
encode_load_round_trips :: proc(test: ^testing.T) {
	original := sample_program()
	defer engine.destroy(&original)

	binary := engine.encode(original)
	defer delete(binary)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	binary_again := engine.encode(loaded)
	defer delete(binary_again)
	testing.expect(test, slice.equal(binary, binary_again), "re-encoding a loaded program must be byte-identical")

	value, run_error := engine.run(&loaded, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

@(test)
load_rejects_bad_magic :: proc(test: ^testing.T) {
	program := sample_program()
	defer engine.destroy(&program)
	binary := engine.encode(program)
	defer delete(binary)

	binary[0] = 'X'
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Bad_Magic)
}

@(test)
load_rejects_bad_version :: proc(test: ^testing.T) {
	program := sample_program()
	defer engine.destroy(&program)
	binary := engine.encode(program)
	defer delete(binary)

	binary[4] = 99
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Bad_Version)
}

@(test)
load_rejects_truncated_data :: proc(test: ^testing.T) {
	program := sample_program()
	defer engine.destroy(&program)
	binary := engine.encode(program)
	defer delete(binary)

	_, load_error := engine.load(binary[:len(binary) - 4])
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)
}

@(test)
load_rejects_trailing_data :: proc(test: ^testing.T) {
	program := sample_program()
	defer engine.destroy(&program)
	binary := engine.encode(program)
	defer delete(binary)

	extended := make([dynamic]u8)
	defer delete(extended)
	append(&extended, ..binary)
	append(&extended, 0)

	_, load_error := engine.load(extended[:])
	testing.expect_value(test, load_error, engine.Load_Error.Trailing_Data)
}

@(test)
typecheck_rejects_forward_child_reference :: proc(test: ^testing.T) {
	// A child index >= its parent's index would allow cycles; typecheck must
	// refuse it even when the index is in bounds.
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Greater, a = 0, b = 2} // refers forward to node 2
	nodes[2] = {kind = .Number, value = 2}

	program := engine.Program{root = 1, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Child)
}

@(test)
typecheck_rejects_ill_typed_program :: proc(test: ^testing.T) {
	// conditional whose condition is a number, not a truth.
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Noop}
	nodes[2] = {kind = .Conditional, a = 0, b = 1, c = engine.NIL_INDEX}

	program := engine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Type_Error)
}

@(test)
typecheck_rejects_root_out_of_range :: proc(test: ^testing.T) {
	nodes := make([]engine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Noop}

	program := engine.Program{root = 5, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Root)
}

@(test)
typecheck_rejects_bad_string_index :: proc(test: ^testing.T) {
	nodes := make([]engine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .String, a = 3} // no strings exist

	program := engine.Program{root = 0, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
run_reports_division_by_zero :: proc(test: ^testing.T) {
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 10}
	nodes[1] = {kind = .Number, value = 0}
	nodes[2] = {kind = .Quotient, a = 0, b = 1}

	program := engine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	_, run_error := engine.run(&program, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.Division_By_Zero)
}

@(test)
run_rejects_lying_random_host :: proc(test: ^testing.T) {
	// The engine must verify the host's answer lies inside the requested
	// range — a host returning 999 for random(1, 6) is a failed effect.
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Number, value = 6}
	nodes[2] = {kind = .Random, a = 0, b = 1}

	program := engine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	lying_host := engine.Host {
		random = proc(user: rawptr, minimum, maximum: f64) -> (f64, bool) {
			return 999, true
		},
	}
	_, run_error := engine.run(&program, lying_host)
	testing.expect_value(test, run_error, engine.Run_Error.Effect_Failed)
}

@(test)
run_rejects_inverted_random_range :: proc(test: ^testing.T) {
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 6}
	nodes[1] = {kind = .Number, value = 1}
	nodes[2] = {kind = .Random, a = 0, b = 1}

	program := engine.Program{root = 2, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	_, run_error := engine.run(&program, engine.default_host())
	testing.expect_value(test, run_error, engine.Run_Error.Invalid_Range)
}

@(test)
run_reports_missing_effect :: proc(test: ^testing.T) {
	// A program that logs, run against a host with no log capability: the
	// engine must fail the effect, not crash.
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "hello"
	nodes := make([]engine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Log, a = 0, b = u32(engine.Log_Level.Info)}

	program := engine.Program{root = 0, nodes = nodes, strings = string_table}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	// A zero host has no log proc.
	_, run_error := engine.run(&program, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.Effect_Failed)
}

@(test)
typecheck_rejects_invalid_boolean_encoding :: proc(test: ^testing.T) {
	// A boolean node must hold exactly 0 or 1.
	nodes := make([]engine.Node, 1)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 7}

	program := engine.Program{root = 0, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Boolean)
}

@(test)
typecheck_rejects_object_with_bad_key_index :: proc(test: ^testing.T) {
	// object entry pairs are (key string index, child index); a key index
	// outside the string table must be refused.
	nodes := make([]engine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Object, a = 0, b = 1}
	children := []u32{9, 0} // key string index 9, but no strings exist
	program := engine.Program{root = 1, nodes = nodes, children = children}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
composite_values_round_trip_through_the_binary :: proc(test: ^testing.T) {
	// array [number(1), boolean(true)] — hand-built, postorder.
	string_table := make([]string, 0)
	defer delete(string_table)
	nodes := make([]engine.Node, 3)
	defer delete(nodes)
	nodes[0] = {kind = .Number, value = 1}
	nodes[1] = {kind = .Boolean, a = 1}
	nodes[2] = {kind = .Array, a = 0, b = 2}
	children := []u32{0, 1}
	original := engine.Program{root = 2, nodes = nodes, children = children, strings = string_table}
	testing.expect_value(test, engine.typecheck(original), engine.Load_Error.None)

	binary := engine.encode(original)
	defer delete(binary)
	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	value, run_error := engine.run(&loaded, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expectf(
		test,
		engine.equal_values(value, []engine.Value{1.0, true}),
		"expected [1, true], got %v",
		value,
	)
}

@(test)
verify_output_checks_value_shapes :: proc(test: ^testing.T) {
	testing.expect_value(test, engine.verify_output(nil, .Null), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(true, .Boolean), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(1.5, .Number), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output("hi", .String), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(nil, .Any), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(true, .Number), engine.Run_Error.Invalid_Output)
	testing.expect_value(test, engine.verify_output(nil, .Boolean), engine.Run_Error.Invalid_Output)
}

@(test)
typecheck_rejects_guard_with_bad_message_index :: proc(test: ^testing.T) {
	// guard's message must point into the string table.
	nodes := make([]engine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 1}
	nodes[1] = {kind = .Guard, a = 0, b = 4} // no strings exist

	program := engine.Program{root = 1, nodes = nodes}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
typecheck_rejects_matches_with_invalid_pattern :: proc(test: ^testing.T) {
	// A binary carrying a pattern that does not compile must be refused at
	// load time, not discovered mid-run.
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "(unclosed"
	nodes := make([]engine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .String, a = 0}
	nodes[1] = {kind = .Matches, a = 0, b = 0}

	program := engine.Program{root = 1, nodes = nodes, strings = string_table}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Pattern)
}

@(test)
a_failed_guard_records_its_message_on_the_engine :: proc(test: ^testing.T) {
	string_table := make([]string, 1)
	defer delete(string_table)
	string_table[0] = "health must stay positive"
	nodes := make([]engine.Node, 2)
	defer delete(nodes)
	nodes[0] = {kind = .Boolean, a = 0} // false
	nodes[1] = {kind = .Guard, a = 0, b = 0}

	program := engine.Program{root = 1, nodes = nodes, strings = string_table}
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	running_engine := engine.Engine {
		program = &program,
	}
	_, run_error := engine.run(&running_engine)
	testing.expect_value(test, run_error, engine.Run_Error.Guard_Failed)
	testing.expect_value(test, running_engine.failed_guard_message, "health must stay positive")
}

@(test)
format_version_is_three :: proc(test: ^testing.T) {
	testing.expect_value(test, engine.FORMAT_VERSION, u16(3))
}

@(test)
typecheck_rejects_unregistered_kind :: proc(test: ^testing.T) {
	nodes := make([]engine.Node, 1)
	nodes[0] = {kind = .Invalid} // no runtime is ever registered for .Invalid
	program := engine.Program{root = 0, nodes = nodes, children = make([]u32, 0), strings = make([]string, 0)}
	defer engine.destroy(&program)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Kind)
}
