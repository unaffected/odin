package tests

// The validation suite: the guard domain (predicates), collection/length
// (the measuring task the size rules compose from), and flow/guard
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
NUMBER_FIVE :: `{"type": "value.number", "value": 5}`

// --- ordering and range guards ---

@(private = "file")
expect_ordering :: proc(test: ^testing.T, task: string, left, right: f64, expected: bool, location := #caller_location) {
	source := fmt.tprintf(
		`{{"type": %q, "left": {{"type": "value.number", "value": %v}}, "right": {{"type": "value.number", "value": %v}}}}`,
		task,
		left,
		right,
	)
	expect_guard_result(test, source, expected, location)
}

@(test)
ordering_guards_compare_numbers :: proc(test: ^testing.T) {
	expect_ordering(test, "guard.greater_or_equal", 5, 5, true)
	expect_ordering(test, "guard.greater_or_equal", 4, 5, false)
	expect_ordering(test, "guard.less", 4, 5, true)
	expect_ordering(test, "guard.less", 5, 5, false)
	expect_ordering(test, "guard.less_or_equal", 5, 5, true)
	expect_ordering(test, "guard.less_or_equal", 6, 5, false)
}

@(test)
between_excludes_its_bounds_and_between_or_equal_includes_them :: proc(test: ^testing.T) {
	between :: `"minimum": {"type": "value.number", "value": 1}, "maximum": {"type": "value.number", "value": 10}`
	expect_guard_result(test, `{"type": "guard.between", "value": `+NUMBER_FIVE+`, `+between+`}`, true)
	expect_guard_result(test, `{"type": "guard.between", "value": {"type": "value.number", "value": 1}, `+between+`}`, false)
	expect_guard_result(test, `{"type": "guard.between", "value": {"type": "value.number", "value": 10}, `+between+`}`, false)
	expect_guard_result(test, `{"type": "guard.between_or_equal", "value": {"type": "value.number", "value": 1}, `+between+`}`, true)
	expect_guard_result(test, `{"type": "guard.between_or_equal", "value": {"type": "value.number", "value": 10}, `+between+`}`, true)
	expect_guard_result(test, `{"type": "guard.between_or_equal", "value": {"type": "value.number", "value": 11}, `+between+`}`, false)
}

@(test)
between_rejects_a_missing_bound :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "guard.between", "value": `+NUMBER_FIVE+`, "minimum": {"type": "value.number", "value": 1}}`,
		"$", `The "maximum" field of "guard.between" is missing.`)
}

// --- equality across every value type ---

@(test)
equals_compares_any_two_values_deeply :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "guard.equal", "left": {"type": "value.text", "value": "ruthless"}, "right": {"type": "value.text", "value": "ruthless"}}`, true)
	expect_guard_result(test,
		`{"type": "guard.equal", "left": {"type": "value.text", "value": "5"}, "right": {"type": "value.number", "value": 5}}`, false)
	expect_guard_result(test,
		`{"type": "guard.equal", "left": {"type": "value.toggle", "value": true}, "right": {"type": "value.toggle", "value": true}}`, true)
	expect_guard_result(test,
		`{"type": "guard.equal", "left": {"type": "value.null"}, "right": {"type": "value.null"}}`, true)
	expect_guard_result(test,
		`{"type": "guard.equal",
			"left": {"type": "value.list", "items": [{"type": "value.number", "value": 1}, {"type": "value.text", "value": "two"}]},
			"right": {"type": "value.list", "items": [{"type": "value.number", "value": 1}, {"type": "value.text", "value": "two"}]}}`, true)
	expect_guard_result(test,
		`{"type": "guard.equal",
			"left": {"type": "value.dictionary", "entries": {"health": {"type": "value.number", "value": 100}}},
			"right": {"type": "value.dictionary", "entries": {"health": {"type": "value.number", "value": 100}}}}`, true)
	expect_guard_result(test,
		`{"type": "guard.equal",
			"left": {"type": "value.dictionary", "entries": {"health": {"type": "value.number", "value": 100}}},
			"right": {"type": "value.dictionary", "entries": {"health": {"type": "value.number", "value": 99}}}}`, false)
}

// --- type guards ---

@(test)
type_guards_examine_any_value :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.null"}, "kind": "null"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.number", "value": 0}, "kind": "null"}`, false)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.toggle", "value": false}, "kind": "toggle"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": `+NUMBER_FIVE+`, "kind": "number"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.text", "value": "5"}, "kind": "number"}`, false)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.text", "value": "hello"}, "kind": "text"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.list", "items": []}, "kind": "list"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.dictionary", "entries": {}}, "kind": "dictionary"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.list", "items": []}, "kind": "dictionary"}`, false)
	expect_guard_result(test, `{"type": "value.is_type", "value": {"type": "value.null"}, "kind": "any"}`, true)
	expect_guard_result(test, `{"type": "value.is_type", "value": `+NUMBER_FIVE+`, "kind": "any"}`, true)
}

@(test)
type_guard_rejects_unknown_kind :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "value.is_type", "value": {"type": "value.null"}, "kind": "float"}`,
		"$", `The "kind" field of "value.is_type" must be one of`)
}

// --- number guards ---

@(test)
number_guards_test_sign_wholeness_and_divisibility :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "number.positive", "value": `+NUMBER_FIVE+`}`, true)
	expect_guard_result(test, `{"type": "number.positive", "value": {"type": "value.number", "value": 0}}`, false)
	expect_guard_result(test, `{"type": "number.negative", "value": {"type": "value.number", "value": -3}}`, true)
	expect_guard_result(test, `{"type": "number.negative", "value": {"type": "value.number", "value": 0}}`, false)
	expect_guard_result(test, `{"type": "number.integer", "value": {"type": "value.number", "value": 42}}`, true)
	expect_guard_result(test, `{"type": "number.integer", "value": {"type": "value.number", "value": 42.5}}`, false)
	expect_guard_result(test, `{"type": "number.multiple_of", "value": {"type": "value.number", "value": 12}, "divisor": {"type": "value.number", "value": 3}}`, true)
	expect_guard_result(test, `{"type": "number.multiple_of", "value": {"type": "value.number", "value": 13}, "divisor": {"type": "value.number", "value": 3}}`, false)
}

@(test)
divisible_by_zero_is_an_error_not_a_crash :: proc(test: ^testing.T) {
	// The zero arrives dynamically — a literal zero is caught at compile
	// time by the collapse pass (see the collapse suite).
	_, run_error, _ := guard_pipeline(test,
		`{"type": "number.multiple_of", "value": `+NUMBER_FIVE+`, "divisor": {"type": "context.get",
			"key": {"type": "value.text", "value": "missing"},
			"fallback": {"type": "value.number", "value": 0}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Division_By_Zero)
}

// --- string guards ---

@(test)
string_guards_search_prefix_and_suffix :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "text.contains", "value": {"type": "value.text", "value": "ruthless engine"}, "search": {"type": "value.text", "value": "less"}}`, true)
	expect_guard_result(test,
		`{"type": "text.contains", "value": {"type": "value.text", "value": "ruthless engine"}, "search": {"type": "value.text", "value": "mercy"}}`, false)
	expect_guard_result(test,
		`{"type": "text.starts_with", "value": {"type": "value.text", "value": "ruthless"}, "prefix": {"type": "value.text", "value": "ruth"}}`, true)
	expect_guard_result(test,
		`{"type": "text.starts_with", "value": {"type": "value.text", "value": "ruthless"}, "prefix": {"type": "value.text", "value": "less"}}`, false)
	expect_guard_result(test,
		`{"type": "text.ends_with", "value": {"type": "value.text", "value": "ruthless"}, "suffix": {"type": "value.text", "value": "less"}}`, true)
	expect_guard_result(test,
		`{"type": "text.ends_with", "value": {"type": "value.text", "value": "ruthless"}, "suffix": {"type": "value.text", "value": "ruth"}}`, false)
}

@(test)
matches_runs_a_regular_expression :: proc(test: ^testing.T) {
	expect_guard_result(test,
		`{"type": "text.matches", "value": {"type": "value.text", "value": "cody@unaffectedstudios.com"}, "pattern": "^[^@]+@[^@]+\\.[a-z]+$"}`, true)
	expect_guard_result(test,
		`{"type": "text.matches", "value": {"type": "value.text", "value": "not an email"}, "pattern": "^[^@]+@[^@]+\\.[a-z]+$"}`, false)
	expect_guard_result(test,
		`{"type": "text.matches", "value": {"type": "value.text", "value": "abc123"}, "pattern": "[0-9]+"}`, true)
}

@(test)
matches_rejects_an_invalid_pattern_at_author_time :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "text.matches", "value": {"type": "value.text", "value": "x"}, "pattern": "(unclosed"}`,
		"$", "not a valid regular expression")
}

@(test)
matches_requires_a_string_value :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "text.matches", "value": `+NUMBER_FIVE+`, "pattern": "x"}`,
		"$.value", `The "value" field of "text.matches" must produce text, but "value.number" produces a number.`)
}

// --- collection/length, and composing size rules from it ---

@(test)
length_measures_strings_arrays_and_objects :: proc(test: ^testing.T) {
	expect_guard_result(test, `{"type": "value.length", "value": {"type": "value.text", "value": "héllo"}}`, 5.0)
	expect_guard_result(test, `{"type": "value.length", "value": {"type": "value.text", "value": ""}}`, 0.0)
	expect_guard_result(test,
		`{"type": "value.length", "value": {"type": "value.list", "items": [{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}]}}`, 2.0)
	expect_guard_result(test,
		`{"type": "value.length", "value": {"type": "value.dictionary", "entries": {"a": {"type": "value.null"}, "b": {"type": "value.null"}}}}`, 2.0)
}

@(test)
length_composes_with_number_guards :: proc(test: ^testing.T) {
	// The engine's answer to length_between: between over length.
	expect_guard_result(test, `{
		"type": "guard.between_or_equal",
		"value": {"type": "value.length", "value": {"type": "value.text", "value": "ruthless"}},
		"minimum": {"type": "value.number", "value": 3},
		"maximum": {"type": "value.number", "value": 10}
	}`, true)
}

@(test)
length_rejects_an_unmeasurable_value_at_author_time :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "value.length", "value": `+NUMBER_FIVE+`}`,
		"$", `The "value" field of "value.length" must produce text, a list, or a dictionary, but this produces a number.`)
}

// --- flow/guard: enforcement ---

@(test)
a_passing_guard_outputs_null_and_lets_the_sequence_continue :: proc(test: ^testing.T) {
	expect_guard_result(test, `{
		"type": "flow.sequence",
		"steps": [
			{"type": "flow.guard",
				"condition": {"type": "number.positive", "value": `+NUMBER_FIVE+`},
				"message": "the value must be positive"},
			{"type": "value.text", "value": "reached"}
		]
	}`, "reached")
}

@(test)
a_failing_guard_stops_the_run_and_surfaces_its_message :: proc(test: ^testing.T) {
	value, run_error, failed_guard_message := guard_pipeline(test, `{
		"type": "flow.sequence",
		"steps": [
			{"type": "flow.guard",
				"condition": {"type": "number.positive", "value": {"type": "context.get",
					"key": {"type": "value.text", "value": "missing"},
					"fallback": {"type": "value.number", "value": -1}}},
				"message": "the value must be positive"},
			{"type": "value.text", "value": "unreachable"}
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
		"type": "logic.all",
		"conditions": [
			{"type": "number.integer", "value": {"type": "value.number", "value": 42}},
			{"type": "number.positive", "value": {"type": "value.number", "value": 42}},
			{"type": "guard.between_or_equal",
				"value": {"type": "value.number", "value": 42},
				"minimum": {"type": "value.number", "value": 1},
				"maximum": {"type": "value.number", "value": 255}}
		]
	}`, true)
}

@(test)
guard_rejects_a_non_boolean_condition :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "flow.guard", "condition": `+NUMBER_FIVE+`, "message": "x"}`,
		"$.condition", `The "condition" field of "flow.guard" must produce a toggle, but "value.number" produces a number.`)
}

@(test)
guard_requires_a_message :: proc(test: ^testing.T) {
	expect_guard_problem(test,
		`{"type": "flow.guard", "condition": {"type": "value.toggle", "value": true}}`,
		"$", `The "message" field of "flow.guard" is missing.`)
}

// A condition whose static type is only .Any — a bare context.get — is
// author-legal: validate_fields accepts an .Any producer wherever a toggle
// is wanted, because the value's real kind is a run-time fact. Load-time
// typechecking must accept it too, or the compiler panics on
// `assert(encode_error == .None)` for a schema its own validator passed.
// The run-time re-check in resolve_boolean_operand is what keeps this
// honest: a non-toggle condition fails the run with .Type_Mismatch.

@(private = "file")
CONTEXT_CONDITION :: `{"type": "context.get", "key": {"type": "value.text", "value": "allowed"}}`

@(private = "file")
run_with_seeded_toggle :: proc(test: ^testing.T, source: string, allowed: engine.Value) -> (result: engine.Value, run_error: engine.Run_Error) {
	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["allowed"] = allowed
	running, program, value, error := run_with_context(test, source, seed)
	defer destroy_run(&running, &program)
	if text, is_text := value.(string); is_text {
		value = strings.clone(text, context.temp_allocator)
	}
	return value, error
}

@(test)
guard_accepts_a_context_supplied_condition :: proc(test: ^testing.T) {
	source := `{"type": "flow.guard", "condition": ` + CONTEXT_CONDITION + `, "message": "not allowed"}`

	_, passing_error := run_with_seeded_toggle(test, source, true)
	testing.expect_value(test, passing_error, engine.Run_Error.None)

	_, failing_error := run_with_seeded_toggle(test, source, false)
	testing.expect_value(test, failing_error, engine.Run_Error.Guard_Failed)

	// The context held text where a toggle was wanted: the run-time check
	// catches what the load-time check deliberately let through.
	_, mismatch_error := run_with_seeded_toggle(test, source, "yes")
	testing.expect_value(test, mismatch_error, engine.Run_Error.Type_Mismatch)
}

@(test)
conditional_accepts_a_context_supplied_condition :: proc(test: ^testing.T) {
	source :=
		`{"type": "flow.conditional", "condition": ` +
		CONTEXT_CONDITION +
		`, "on_pass": {"type": "value.text", "value": "passed"}, "on_fail": {"type": "value.text", "value": "failed"}}`

	passing_value, passing_error := run_with_seeded_toggle(test, source, true)
	testing.expect_value(test, passing_error, engine.Run_Error.None)
	testing.expect_value(test, passing_value.(string), "passed")

	failing_value, failing_error := run_with_seeded_toggle(test, source, false)
	testing.expect_value(test, failing_error, engine.Run_Error.None)
	testing.expect_value(test, failing_value.(string), "failed")

	_, mismatch_error := run_with_seeded_toggle(test, source, f64(1))
	testing.expect_value(test, mismatch_error, engine.Run_Error.Type_Mismatch)
}
