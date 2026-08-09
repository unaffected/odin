package tests

// The validation suite: the guard domain (predicates), collection/length
// (the measuring component the size rules compose from), and flow/guard
// (enforcement). Every test runs the full production pipeline: compile
// schema -> encode -> load binary -> run.

import "core:fmt"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

// Full pipeline against a bare host, keeping the engine so tests can read
// failed_guard_message. Returned values are deep-cloned into the temp
// allocator so the caller never dangles.
@(private = "file")
guard_pipeline :: proc(
	test: ^testing.T,
	source: string,
	location := #caller_location,
) -> (value: engine.Value, run_error: engine.Run_Error, failed_guard_message: string) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return nil, .None, ""
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None, loc = location)
	if load_error != .None {
		delete(binary)
		return nil, .None, ""
	}
	defer engine.destroy(&loaded)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running_engine := engine.Engine {
		program     = &loaded,
		host        = engine.default_host(),
		run_context = &run_context,
	}
	defer delete(running_engine.frames)
	value, run_error = engine.run(&running_engine)
	value = engine.clone_value(value, context.temp_allocator)
	failed_guard_message = strings.clone(running_engine.failed_guard_message, context.temp_allocator)
	return
}

@(private = "file")
expect_guard_result :: proc(test: ^testing.T, source: string, expected: engine.Value, location := #caller_location) {
	value, run_error, _ := guard_pipeline(test, source, location)
	testing.expect_value(test, run_error, engine.Run_Error.None, loc = location)
	testing.expectf(test, engine.equal_values(value, expected), "expected %v, got %v", expected, value, loc = location)
}

@(private = "file")
expect_guard_problem :: proc(test: ^testing.T, source: string, path: string, fragment: string, location := #caller_location) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expect(test, !ok, "expected compile to fail", loc = location)
	if ok {
		compiler.destroy_report(&report)
		engine.destroy(&program)
		return
	}
	defer compiler.destroy_report(&report)
	testing.expectf(test, len(report.problems) == 1, "expected exactly one problem, got %v", report.problems, loc = location)
	if len(report.problems) != 1 {
		return
	}
	problem := report.problems[0]
	testing.expect_value(test, problem.path, path, loc = location)
	testing.expectf(test, strings.contains(problem.message, fragment), "problem %q does not contain %q", problem.message, fragment, loc = location)
}

@(private = "file")
NUMBER_FIVE :: `{"type": "number", "value": 5}`

// --- ordering and range guards ---

@(private = "file")
expect_ordering :: proc(test: ^testing.T, component: string, left, right: f64, expected: bool, location := #caller_location) {
	source := fmt.tprintf(
		`{{"type": %q, "left": {{"type": "number", "value": %v}}, "right": {{"type": "number", "value": %v}}}}`,
		component,
		left,
		right,
	)
	expect_guard_result(test, source, expected, location)
}

@(test)
ordering_guards_compare_numbers :: proc(test: ^testing.T) {
	expect_ordering(test, "greater_or_equal", 5, 5, true)
	expect_ordering(test, "greater_or_equal", 4, 5, false)
	expect_ordering(test, "less", 4, 5, true)
	expect_ordering(test, "less", 5, 5, false)
	expect_ordering(test, "less_or_equal", 5, 5, true)
	expect_ordering(test, "less_or_equal", 6, 5, false)
}

@(test)
between_excludes_its_bounds_and_between_or_equal_includes_them :: proc(test: ^testing.T) {
	between :: `"minimum": {"type": "number", "value": 1}, "maximum": {"type": "number", "value": 10}`
	expect_guard_result(test, `{"type": "between", "value": `+NUMBER_FIVE+`, `+between+`}`, true)
	expect_guard_result(test, `{"type": "between", "value": {"type": "number", "value": 1}, `+between+`}`, false)
	expect_guard_result(test, `{"type": "between", "value": {"type": "number", "value": 10}, `+between+`}`, false)
	expect_guard_result(test, `{"type": "between_or_equal", "value": {"type": "number", "value": 1}, `+between+`}`, true)
	expect_guard_result(test, `{"type": "between_or_equal", "value": {"type": "number", "value": 10}, `+between+`}`, true)
	expect_guard_result(test, `{"type": "between_or_equal", "value": {"type": "number", "value": 11}, `+between+`}`, false)
}

@(test)
between_rejects_a_missing_bound :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "between", "value": `+NUMBER_FIVE+`, "minimum": {"type": "number", "value": 1}}`,
		"$", `The "maximum" field of "between" is missing.`)
}

// --- equality across every value type ---

@(test)
equals_compares_any_two_values_deeply :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "equals", "left": {"type": "text", "value": "ruthless"}, "right": {"type": "text", "value": "ruthless"}}`, true)
	expect_guard_result(test,
		`{"type": "equals", "left": {"type": "text", "value": "5"}, "right": {"type": "number", "value": 5}}`, false)
	expect_guard_result(test,
		`{"type": "equals", "left": {"type": "toggle", "value": true}, "right": {"type": "toggle", "value": true}}`, true)
	expect_guard_result(test,
		`{"type": "equals", "left": {"type": "null"}, "right": {"type": "null"}}`, true)
	expect_guard_result(test,
		`{"type": "equals",
			"left": {"type": "list", "items": [{"type": "number", "value": 1}, {"type": "text", "value": "two"}]},
			"right": {"type": "list", "items": [{"type": "number", "value": 1}, {"type": "text", "value": "two"}]}}`, true)
	expect_guard_result(test,
		`{"type": "equals",
			"left": {"type": "dictionary", "entries": {"health": {"type": "number", "value": 100}}},
			"right": {"type": "dictionary", "entries": {"health": {"type": "number", "value": 100}}}}`, true)
	expect_guard_result(test,
		`{"type": "equals",
			"left": {"type": "dictionary", "entries": {"health": {"type": "number", "value": 100}}},
			"right": {"type": "dictionary", "entries": {"health": {"type": "number", "value": 99}}}}`, false)
}

// --- type guards ---

@(test)
type_guards_examine_any_value :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "is_null", "value": {"type": "null"}}`, true)
	expect_guard_result(test, `{"type": "is_null", "value": {"type": "number", "value": 0}}`, false)
	expect_guard_result(test, `{"type": "is_toggle", "value": {"type": "toggle", "value": false}}`, true)
	expect_guard_result(test, `{"type": "is_number", "value": `+NUMBER_FIVE+`}`, true)
	expect_guard_result(test, `{"type": "is_number", "value": {"type": "text", "value": "5"}}`, false)
	expect_guard_result(test, `{"type": "is_text", "value": {"type": "text", "value": "hello"}}`, true)
	expect_guard_result(test, `{"type": "is_list", "value": {"type": "list", "items": []}}`, true)
	expect_guard_result(test, `{"type": "is_dictionary", "value": {"type": "dictionary", "entries": {}}}`, true)
	expect_guard_result(test, `{"type": "is_dictionary", "value": {"type": "list", "items": []}}`, false)
	expect_guard_result(test, `{"type": "is_any", "value": {"type": "null"}}`, true)
	expect_guard_result(test, `{"type": "is_any", "value": `+NUMBER_FIVE+`}`, true)
}

// --- number guards ---

@(test)
number_guards_test_sign_wholeness_and_divisibility :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "positive", "value": `+NUMBER_FIVE+`}`, true)
	expect_guard_result(test, `{"type": "positive", "value": {"type": "number", "value": 0}}`, false)
	expect_guard_result(test, `{"type": "negative", "value": {"type": "number", "value": -3}}`, true)
	expect_guard_result(test, `{"type": "negative", "value": {"type": "number", "value": 0}}`, false)
	expect_guard_result(test, `{"type": "integer", "value": {"type": "number", "value": 42}}`, true)
	expect_guard_result(test, `{"type": "integer", "value": {"type": "number", "value": 42.5}}`, false)
	expect_guard_result(test, `{"type": "divisible", "value": {"type": "number", "value": 12}, "divisor": {"type": "number", "value": 3}}`, true)
	expect_guard_result(test, `{"type": "divisible", "value": {"type": "number", "value": 13}, "divisor": {"type": "number", "value": 3}}`, false)
}

@(test)
divisible_by_zero_is_an_error_not_a_crash :: proc(test: ^testing.T) {
	// The zero arrives dynamically — a literal zero is caught at compile
	// time by the collapse pass (see the collapse suite).
	_, run_error, _ := guard_pipeline(test,
		`{"type": "divisible", "value": `+NUMBER_FIVE+`, "divisor": {"type": "context_get",
			"key": {"type": "text", "value": "missing"},
			"fallback": {"type": "number", "value": 0}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Division_By_Zero)
}

// --- string guards ---

@(test)
string_guards_search_prefix_and_suffix :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "contains", "value": {"type": "text", "value": "ruthless engine"}, "search": {"type": "text", "value": "less"}}`, true)
	expect_guard_result(test,
		`{"type": "contains", "value": {"type": "text", "value": "ruthless engine"}, "search": {"type": "text", "value": "mercy"}}`, false)
	expect_guard_result(test,
		`{"type": "starts_with", "value": {"type": "text", "value": "ruthless"}, "prefix": {"type": "text", "value": "ruth"}}`, true)
	expect_guard_result(test,
		`{"type": "starts_with", "value": {"type": "text", "value": "ruthless"}, "prefix": {"type": "text", "value": "less"}}`, false)
	expect_guard_result(test,
		`{"type": "ends_with", "value": {"type": "text", "value": "ruthless"}, "suffix": {"type": "text", "value": "less"}}`, true)
	expect_guard_result(test,
		`{"type": "ends_with", "value": {"type": "text", "value": "ruthless"}, "suffix": {"type": "text", "value": "ruth"}}`, false)
}

@(test)
matches_runs_a_regular_expression :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "matches", "value": {"type": "text", "value": "cody@unaffectedstudios.com"}, "pattern": "^[^@]+@[^@]+\\.[a-z]+$"}`, true)
	expect_guard_result(test,
		`{"type": "matches", "value": {"type": "text", "value": "not an email"}, "pattern": "^[^@]+@[^@]+\\.[a-z]+$"}`, false)
	expect_guard_result(test,
		`{"type": "matches", "value": {"type": "text", "value": "abc123"}, "pattern": "[0-9]+"}`, true)
}

@(test)
matches_rejects_an_invalid_pattern_at_author_time :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "matches", "value": {"type": "text", "value": "x"}, "pattern": "(unclosed"}`,
		"$", "not a valid regular expression")
}

@(test)
matches_requires_a_string_value :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "matches", "value": `+NUMBER_FIVE+`, "pattern": "x"}`,
		"$.value", `The "value" field of "matches" must produce text, but "number" produces a number.`)
}

// --- collection/length, and composing size rules from it ---

@(test)
length_measures_strings_arrays_and_objects :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "length", "value": {"type": "text", "value": "héllo"}}`, 5.0)
	expect_guard_result(test, `{"type": "length", "value": {"type": "text", "value": ""}}`, 0.0)
	expect_guard_result(test,
		`{"type": "length", "value": {"type": "list", "items": [{"type": "number", "value": 1}, {"type": "number", "value": 2}]}}`, 2.0)
	expect_guard_result(test,
		`{"type": "length", "value": {"type": "dictionary", "entries": {"a": {"type": "null"}, "b": {"type": "null"}}}}`, 2.0)
}

@(test)
length_composes_with_number_guards :: proc(test: ^testing.T) {
	// The engine's answer to length_between: between over length.
	expect_guard_result(test, `{
		"type": "between_or_equal",
		"value": {"type": "length", "value": {"type": "text", "value": "ruthless"}},
		"minimum": {"type": "number", "value": 3},
		"maximum": {"type": "number", "value": 10}
	}`, true)
}

@(test)
length_rejects_an_unmeasurable_value_at_author_time :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "length", "value": `+NUMBER_FIVE+`}`,
		"$", `The "value" field of "length" must produce text, a list, or a dictionary, but this produces a number.`)
}

// --- flow/guard: enforcement ---

@(test)
a_passing_guard_outputs_null_and_lets_the_sequence_continue :: proc(test: ^testing.T) {
	expect_guard_result(test, `{
		"type": "sequence",
		"steps": [
			{"type": "guard",
				"condition": {"type": "positive", "value": `+NUMBER_FIVE+`},
				"message": "the value must be positive"},
			{"type": "text", "value": "reached"}
		]
	}`, "reached")
}

@(test)
a_failing_guard_stops_the_run_and_surfaces_its_message :: proc(test: ^testing.T) {
	value, run_error, failed_guard_message := guard_pipeline(test, `{
		"type": "sequence",
		"steps": [
			{"type": "guard",
				"condition": {"type": "positive", "value": {"type": "context_get",
					"key": {"type": "text", "value": "missing"},
					"fallback": {"type": "number", "value": -1}}},
				"message": "the value must be positive"},
			{"type": "text", "value": "unreachable"}
		]
	}`)
	testing.expect_value(test, run_error, engine.Run_Error.Guard_Failed)
	testing.expect_value(test, failed_guard_message, "the value must be positive")
	testing.expect(test, value == nil, "a failed run must not produce a value")
}

@(test)
guards_compose_with_logic_for_respect_style_rule_sets :: proc(test: ^testing.T) {
	// allOf(intVal, positive, between(1, 255)) — Respect Validation's chain,
	// spelled the engine's way.
	expect_guard_result(test, `{
		"type": "all",
		"conditions": [
			{"type": "integer", "value": {"type": "number", "value": 42}},
			{"type": "positive", "value": {"type": "number", "value": 42}},
			{"type": "between_or_equal",
				"value": {"type": "number", "value": 42},
				"minimum": {"type": "number", "value": 1},
				"maximum": {"type": "number", "value": 255}}
		]
	}`, true)
}

@(test)
guard_rejects_a_non_boolean_condition :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "guard", "condition": `+NUMBER_FIVE+`, "message": "x"}`,
		"$.condition", `The "condition" field of "guard" must produce a toggle, but "number" produces a number.`)
}

@(test)
guard_requires_a_message :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "guard", "condition": {"type": "toggle", "value": true}}`,
		"$", `The "message" field of "guard" is missing.`)
}
