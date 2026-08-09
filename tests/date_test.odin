package tests

// The number-and-date kernel: number.finite (a run-time IEEE-754 guard),
// number.sign (a composite over guard.greater/guard.less/flow.conditional),
// text.parse_date (RFC-3339 / date-only parsing into a structured
// dictionary), and number.leap_year (a composite over
// number.multiple_of/logic.not/logic.all/logic.some).

import "core:fmt"
import "core:math"
import "core:testing"

import "../compiler"
import "../engine"

// A quiet NaN bit pattern — core:math has no nan_f64 constant of its own.
@(private = "file")
nan_f64 :: proc() -> f64 {
	bits := u64(0x7FF8000000000000)
	return transmute(f64)bits
}

// Full pipeline (compile -> encode -> load -> run) with a fresh, empty
// context. Replicated from workflow_test.odin's file-private helper of the
// same name and shape — that one is not exported.
@(private = "file")
run_source :: proc(test: ^testing.T, source: string, location := #caller_location) -> (value: engine.Value, run_error: engine.Run_Error) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None, loc = location)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None, loc = location)
	if load_error != .None {
		delete(binary)
		return nil, .None
	}
	defer engine.destroy(&loaded)

	value, run_error = engine.run(&loaded, engine.Host{})
	value = engine.clone_value(value, context.temp_allocator)
	return
}

// --- number.finite ---

@(test)
finite_is_false_for_positive_and_negative_infinity_and_nan_at_run_time :: proc(test: ^testing.T) {
	// A literal Infinity/NaN is not authorable JSON, so the value must
	// arrive through context at run time — a compile-time fold of a
	// literal division by zero is a different, already-covered problem.
	source := `{
		"type": "number.finite",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}}`

	positive_seed := make(map[string]engine.Value, context.temp_allocator)
	positive_seed["x"] = math.inf_f64(1)
	positive_running, positive_program, positive_infinity, positive_error := run_with_context(test, source, positive_seed)
	defer destroy_run(&positive_running, &positive_program)
	testing.expect_value(test, positive_error, engine.Run_Error.None)
	testing.expect_value(test, positive_infinity.(bool), false)

	negative_seed := make(map[string]engine.Value, context.temp_allocator)
	negative_seed["x"] = math.inf_f64(-1)
	negative_running, negative_program, negative_infinity, negative_error := run_with_context(test, source, negative_seed)
	defer destroy_run(&negative_running, &negative_program)
	testing.expect_value(test, negative_error, engine.Run_Error.None)
	testing.expect_value(test, negative_infinity.(bool), false)

	nan_seed := make(map[string]engine.Value, context.temp_allocator)
	nan_seed["x"] = nan_f64()
	nan_running, nan_program, not_a_number, nan_error := run_with_context(test, source, nan_seed)
	defer destroy_run(&nan_running, &nan_program)
	testing.expect_value(test, nan_error, engine.Run_Error.None)
	testing.expect_value(test, not_a_number.(bool), false)

	whole_seed := make(map[string]engine.Value, context.temp_allocator)
	whole_seed["x"] = f64(3)
	whole_running, whole_program, whole, whole_error := run_with_context(test, source, whole_seed)
	defer destroy_run(&whole_running, &whole_program)
	testing.expect_value(test, whole_error, engine.Run_Error.None)
	testing.expect_value(test, whole.(bool), true)
}

// --- number.sign ---

@(test)
sign_folds_to_positive_negative_or_zero :: proc(test: ^testing.T) {
	positive, positive_error := run_source(test, `{"type": "number.sign", "value": {"type": "value.number", "value": 3}}`)
	testing.expect_value(test, positive_error, engine.Run_Error.None)
	testing.expect_value(test, positive.(string), "positive")

	negative, negative_error := run_source(test, `{"type": "number.sign", "value": {"type": "value.number", "value": -2}}`)
	testing.expect_value(test, negative_error, engine.Run_Error.None)
	testing.expect_value(test, negative.(string), "negative")

	zero, zero_error := run_source(test, `{"type": "number.sign", "value": {"type": "value.number", "value": 0}}`)
	testing.expect_value(test, zero_error, engine.Run_Error.None)
	testing.expect_value(test, zero.(string), "zero")
}

// --- number.leap_year ---

@(private = "file")
LEAP_YEAR_ROWS := []struct {
	year:     f64,
	expected: bool,
}{{2024, true}, {1900, false}, {2000, true}, {2023, false}}

@(test)
leap_year_applies_the_gregorian_rule :: proc(test: ^testing.T) {
	for row in LEAP_YEAR_ROWS {
		source := fmt.tprintf(`{{"type": "number.leap_year", "value": {{"type": "value.number", "value": %v}}}}`, row.year)
		value, run_error := run_source(test, source)
		testing.expect_value(test, run_error, engine.Run_Error.None)
		testing.expectf(test, value.(bool) == row.expected, "leap_year(%v): expected %v, got %v", row.year, row.expected, value.(bool))
	}
}

// --- text.parse_date ---

@(test)
parse_date_reads_a_date_only_string :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{"type": "text.parse_date", "value": {"type": "value.text", "value": "2024-02-29"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	entries := value.(map[string]engine.Value)
	testing.expect_value(test, entries["year"].(f64), 2024)
	testing.expect_value(test, entries["month"].(f64), 2)
	testing.expect_value(test, entries["day"].(f64), 29)
	testing.expect_value(test, entries["leap_year"].(bool), true)
	testing.expect_value(test, entries["weekday"].(f64), 4) // Thursday, Sunday = 0
}

@(test)
parse_date_reads_a_full_rfc3339_timestamp :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{"type": "text.parse_date", "value": {"type": "value.text", "value": "2026-08-08T12:30:00Z"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	entries := value.(map[string]engine.Value)
	testing.expect_value(test, entries["hour"].(f64), 12)
	testing.expect_value(test, entries["minute"].(f64), 30)
	testing.expect_value(test, entries["timestamp"].(f64), 1786192200)
}

@(test)
parse_date_without_fallback_fails_the_run_on_unparseable_text :: proc(test: ^testing.T) {
	// The broken text arrives dynamically — a static one is caught at
	// compile time by the collapse pass (see codec.json_parse's identical
	// test in workflow_test.odin).
	_, run_error := run_source(test, `{
		"type": "text.parse_date",
		"value": {"type": "context.get",
			"key": {"type": "value.text", "value": "missing"},
			"fallback": {"type": "value.text", "value": "not a date"}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Parse_Failed)
}

@(test)
parse_date_with_fallback_resolves_it_on_unparseable_text :: proc(test: ^testing.T) {
	// parse_date's declared output type is a structural Dictionary (unlike
	// codec.json_parse, whose output is Any) — verify enforces that the
	// runtime result, fallback or not, is at least kind Dictionary. So the
	// fallback here is itself a dictionary, not an arbitrary value.
	value, run_error := run_source(test, `{
		"type": "text.parse_date",
		"value": {"type": "value.text", "value": "not a date"},
		"fallback": {"type": "value.dictionary", "entries": {"ok": {"type": "value.toggle", "value": true}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	entries := value.(map[string]engine.Value)
	testing.expect_value(test, entries["ok"].(bool), true)
}
