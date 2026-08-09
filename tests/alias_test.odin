package tests

import "core:slice"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

// An alias validates with its own (narrowed) surface: bound fields are
// unknown fields on the alias.
@(test)
test_alias_rejects_bound_field :: proc(t: ^testing.T) {
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number",
		"value": {"type": "value.number", "value": 1},
		"kind": "text"
	}`))
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok)
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, "number.is_number") && strings.contains(problem.message, "kind") {
			found = true
		}
	}
	testing.expect(t, found)
	_ = program
}

// Golden rule: an alias chain compiles byte-identical to the hand-written
// primitive equivalent.
@(test)
test_alias_encodes_byte_identical :: proc(t: ^testing.T) {
	aliased, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&aliased)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(aliased.bytes, direct.bytes))
}

// The golden erasure guarantee, three hops deep: number.whole aliases
// number.is_number, which aliases value.is_type. All three compile
// byte-identical.
@(test)
test_three_hop_alias_chain_byte_identical :: proc(t: ^testing.T) {
	chained, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.whole", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&chained)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(chained.bytes, direct.bytes))
}

// number.even, over an impure child, compiles byte-identical to the
// hand-written number.multiple_of with a literal divisor of 2 — proving the
// f64 bound-literal synthesizes the same value.number node the alias
// machinery is documented to produce for a Task-shaped field.
@(test)
test_number_even_encodes_byte_identical :: proc(t: ^testing.T) {
	aliased, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.even", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&aliased)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "number.multiple_of",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}},
		"divisor": {"type": "value.number", "value": 2}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(aliased.bytes, direct.bytes))
}

// Compiles, encodes, loads, and runs source, expecting a clean run and
// returning the boolean result.
@(private = "file")
run_toggle :: proc(t: ^testing.T, source: string, location := #caller_location) -> bool {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(t, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return false
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(t, encode_error, engine.Load_Error.None, loc = location)

	loaded, load_error := engine.load(binary)
	testing.expect_value(t, load_error, engine.Load_Error.None, loc = location)
	defer engine.destroy(&loaded)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running_engine := engine.Engine {
		program     = &loaded,
		host        = engine.default_host(),
		run_context = &run_context,
	}
	defer delete(running_engine.frames)
	value, run_error := engine.run(&running_engine)
	testing.expect_value(t, run_error, engine.Run_Error.None, loc = location)
	result, is_toggle := value.(bool)
	testing.expect(t, is_toggle, loc = location)
	return result
}

// number.odd is a composite compiling to .None over a single
// .Multiple_Of(value, 2) node — proving the chain runs correctly, not just
// that it compiles.
@(test)
test_number_odd_runs_correctly :: proc(t: ^testing.T) {
	testing.expect_value(t, run_toggle(t, `{"type": "number.odd", "value": {"type": "value.number", "value": 3}}`), true)
	testing.expect_value(t, run_toggle(t, `{"type": "number.odd", "value": {"type": "value.number", "value": 4}}`), false)
}

// logic.not inverts its condition at run time.
@(test)
test_logic_not_runs_correctly :: proc(t: ^testing.T) {
	testing.expect_value(t, run_toggle(t, `{"type": "logic.not", "condition": {"type": "value.toggle", "value": true}}`), false)
	testing.expect_value(t, run_toggle(t, `{"type": "logic.not", "condition": {"type": "value.toggle", "value": false}}`), true)
}
