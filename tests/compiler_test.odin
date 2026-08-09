#+feature dynamic-literals
package tests

// Ports of the PHP prototype's engine + serializer test suites, plus
// validation tests the prototype never had. Every workflow test runs the full
// production pipeline: compile schema -> encode -> load binary -> run.

import "core:fmt"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

// --- test host: records log effects instead of performing them ---

@(private = "file")
Recorder :: struct {
	entries: [dynamic]string, // "Info:setup", "Error:hello", ...
}

@(private = "file")
record_log :: proc(user: rawptr, level: engine.Log_Level, message: string) -> bool {
	recorder := (^Recorder)(user)
	append(&recorder.entries, fmt.aprintf("%v:%s", level, message))
	return true
}

// Deterministic "random" for tests: always the midpoint of the range.
@(private = "file")
midpoint_random :: proc(user: rawptr, minimum, maximum: f64) -> (f64, bool) {
	return (minimum + maximum) / 2, true
}

@(private = "file")
destroy_recorder :: proc(recorder: ^Recorder) {
	for entry in recorder.entries {
		delete(entry)
	}
	delete(recorder.entries)
}

@(private = "file")
expect_logs :: proc(test: ^testing.T, recorder: Recorder, expected: []string, location := #caller_location) {
	testing.expect_value(test, len(recorder.entries), len(expected), loc = location)
	if len(recorder.entries) != len(expected) {
		return
	}
	for entry, position in expected {
		testing.expect_value(test, recorder.entries[position], entry, loc = location)
	}
}

// Full pipeline: compile -> encode -> load -> run against a recording host.
// Returned values are deep-cloned so the caller never dangles.
@(private = "file")
pipeline :: proc(
	test: ^testing.T,
	source: string,
	recorder: ^Recorder,
	location := #caller_location,
) -> (value: engine.Value, run_error: engine.Run_Error) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None, loc = location)
	if load_error != .None {
		delete(binary)
		return nil, .None
	}
	defer engine.destroy(&loaded)

	host := engine.Host {
		user   = recorder,
		log    = record_log,
		random = midpoint_random,
	}
	value, run_error = engine.run(&loaded, host)
	value = engine.clone_value(value, context.temp_allocator)
	return
}

// The schema must be rejected with exactly one problem — the report never
// lets a single authoring mistake cascade into several sentences.
@(private = "file")
expect_single_problem :: proc(test: ^testing.T, source: string, path: string, fragment: string, location := #caller_location) {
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

// --- workflow semantics (ported from engine.php) ---

@(test)
runs_a_sequence_gated_by_a_compound_condition :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.conditional",
		"condition": {"type": "logic.all", "conditions": [
			{"type": "guard.greater", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 5}},
			{"type": "guard.equal",
				"left": {"type": "number.sum", "left": {"type": "value.number", "value": 2}, "right": {"type": "value.number", "value": 3}},
				"right": {"type": "value.number", "value": 5}}
		]},
		"on_pass": {"type": "flow.sequence", "steps": [
			{"type": "effect.log", "message": "setup"},
			{"type": "effect.log", "message": "process"},
			{"type": "effect.log", "message": "teardown"}
		]}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:setup", "Info:process", "Info:teardown"})
}

@(test)
takes_the_fail_branch_when_any_condition_fails_in_all :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.conditional",
		"condition": {"type": "logic.all", "conditions": [
			{"type": "guard.greater", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 5}},
			{"type": "guard.equal", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 2}}
		]},
		"on_pass": {"type": "effect.log", "message": "passed"},
		"on_fail": {"type": "effect.log", "message": "failed"}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:failed"})
}

@(test)
nests_conditionals_inside_a_sequence :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.sequence",
		"steps": [
			{"type": "effect.log", "message": "A"},
			{"type": "flow.conditional",
				"condition": {"type": "guard.greater", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 100}},
				"on_pass": {"type": "effect.log", "message": "B"},
				"on_fail": {"type": "effect.log", "message": "C"}},
			{"type": "effect.log", "message": "D"}
		]
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:A", "Info:C", "Info:D"})
}

@(test)
nests_conditionals_inside_conditionals :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.conditional",
		"condition": {"type": "guard.greater", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 1}},
		"on_pass": {"type": "flow.conditional",
			"condition": {"type": "guard.equal",
				"left": {"type": "number.product", "left": {"type": "value.number", "value": 3}, "right": {"type": "value.number", "value": 4}},
				"right": {"type": "value.number", "value": 12}},
			"on_pass": {"type": "flow.sequence", "steps": [
				{"type": "effect.log", "message": "outer"},
				{"type": "effect.log", "message": "inner"}
			]},
			"on_fail": {"type": "effect.log", "message": "fallback"}},
		"on_fail": {"type": "effect.log", "message": "fallback"}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:outer", "Info:inner"})
}

@(test)
some_gates_execution_when_at_least_one_condition_matches :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.conditional",
		"condition": {"type": "logic.some", "conditions": [
			{"type": "guard.equal", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 99}},
			{"type": "guard.greater", "left": {"type": "value.number", "value": 50}, "right": {"type": "value.number", "value": 25}},
			{"type": "guard.equal", "left": {"type": "value.number", "value": 7}, "right": {"type": "value.number", "value": 8}}
		]},
		"on_pass": {"type": "effect.log", "message": "executed"}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:executed"})
}

@(test)
none_gates_execution_when_no_condition_matches :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.conditional",
		"condition": {"type": "logic.none", "conditions": [
			{"type": "guard.greater", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 100}},
			{"type": "guard.equal", "left": {"type": "value.number", "value": 3}, "right": {"type": "value.number", "value": 7}}
		]},
		"on_pass": {"type": "effect.log", "message": "safe"},
		"on_fail": {"type": "effect.log", "message": "danger"}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:safe"})
}

@(test)
multi_branch_workflow_with_computed_expressions :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	// value = 10 + 3*5 = 25
	value_json :: `{"type": "number.sum",
		"left": {"type": "value.number", "value": 10},
		"right": {"type": "number.product", "left": {"type": "value.number", "value": 3}, "right": {"type": "value.number", "value": 5}}}`

	_, run_error := pipeline(test, `{
		"type": "flow.sequence",
		"steps": [
			{"type": "flow.conditional",
				"condition": {"type": "guard.greater", "left": `+value_json+`, "right": {"type": "value.number", "value": 50}},
				"on_pass": {"type": "effect.log", "message": "large"},
				"on_fail": {"type": "value.noop"}},
			{"type": "flow.conditional",
				"condition": {"type": "logic.all", "conditions": [
					{"type": "guard.greater", "left": `+value_json+`, "right": {"type": "value.number", "value": 10}},
					{"type": "logic.none", "conditions": [
						{"type": "guard.greater", "left": `+value_json+`, "right": {"type": "value.number", "value": 50}}
					]}
				]},
				"on_pass": {"type": "effect.log", "message": "medium"},
				"on_fail": {"type": "value.noop"}},
			{"type": "flow.conditional",
				"condition": {"type": "guard.equal", "left": `+value_json+`, "right": {"type": "value.number", "value": 25}},
				"on_pass": {"type": "effect.log", "message": "small"},
				"on_fail": {"type": "value.noop"}}
		]
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:medium", "Info:small"})
}

@(test)
handles_a_deeply_nested_tree :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{
		"type": "flow.sequence",
		"steps": [
			{"type": "effect.log", "message": "1"},
			{"type": "flow.sequence", "steps": [
				{"type": "flow.conditional",
					"condition": {"type": "logic.all", "conditions": [
						{"type": "guard.greater", "left": {"type": "value.number", "value": 5}, "right": {"type": "value.number", "value": 1}},
						{"type": "logic.some", "conditions": [
							{"type": "guard.equal", "left": {"type": "value.number", "value": 0}, "right": {"type": "value.number", "value": 1}},
							{"type": "guard.equal",
								"left": {"type": "number.sum", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 1}},
								"right": {"type": "value.number", "value": 2}}
						]}
					]},
					"on_pass": {"type": "flow.sequence", "steps": [
						{"type": "effect.log", "message": "2"},
						{"type": "effect.log", "message": "3"}
					]},
					"on_fail": {"type": "value.noop"}}
			]},
			{"type": "effect.log", "message": "4"}
		]
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Info:1", "Info:2", "Info:3", "Info:4"})
}

@(test)
log_supports_levels :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	_, run_error := pipeline(test, `{"type": "effect.log", "message": "hello", "level": "error"}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	expect_logs(test, recorder, {"Error:hello"})
}

// --- values round-tripped through the binary (ported from serializer.php) ---

@(private = "file")
expect_value_result :: proc(test: ^testing.T, source: string, expected: engine.Value, location := #caller_location) {
	recorder: Recorder
	defer destroy_recorder(&recorder)
	value, run_error := pipeline(test, source, &recorder, location)
	testing.expect_value(test, run_error, engine.Run_Error.None, loc = location)
	testing.expectf(test, engine.equal_values(value, expected), "expected %v, got %v", expected, value, loc = location)
}

@(test)
value_tasks_round_trip :: proc(test: ^testing.T) {
	expect_value_result(test, `{"type": "value.number", "value": 42.5}`, 42.5)
	expect_value_result(test, `{"type": "value.text", "value": "hello"}`, "hello")
	expect_value_result(test, `{"type": "value.toggle", "value": true}`, true)
	expect_value_result(test, `{"type": "value.toggle", "value": false}`, false)
	expect_value_result(test, `{"type": "value.null"}`, nil)
	expect_value_result(test, `{"type": "value.noop"}`, nil)
	expect_value_result(test,
		`{"type": "number.sum", "left": {"type": "value.number", "value": 3}, "right": {"type": "value.number", "value": 7}}`, 10.0)
	expect_value_result(test,
		`{"type": "number.product", "left": {"type": "value.number", "value": 4}, "right": {"type": "value.number", "value": 5}}`, 20.0)
	expect_value_result(test,
		`{"type": "number.quotient", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 4}}`, 2.5)
	expect_value_result(test,
		`{"type": "number.remainder", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 3}}`, 1.0)
	expect_value_result(test,
		`{"type": "guard.equal", "left": {"type": "value.number", "value": 5}, "right": {"type": "value.number", "value": 5}}`, true)
	expect_value_result(test,
		`{"type": "guard.greater", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 3}}`, true)
}

@(test)
sequence_produces_the_value_of_its_last_step :: proc(test: ^testing.T) {
	// The compiler types a sequence by its final step, so a sequence ending
	// in a number is a valid operand for sum.
	recorder: Recorder
	defer destroy_recorder(&recorder)

	value, run_error := pipeline(test, `{
		"type": "number.sum",
		"left": {"type": "flow.sequence", "steps": [
			{"type": "effect.log", "message": "computing"},
			{"type": "value.number", "value": 4}
		]},
		"right": {"type": "value.number", "value": 6}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expectf(test, engine.equal_values(value, 10.0), "expected 10, got %v", value)
	expect_logs(test, recorder, {"Info:computing"})
}

// --- the JSON value tasks: array and object ---

@(test)
array_of_literals_round_trips :: proc(test: ^testing.T) {
	expect_value_result(test,
		`{"type": "value.list", "items": [
			{"type": "value.number", "value": 42},
			{"type": "value.text", "value": "hello"},
			{"type": "value.toggle", "value": true},
			{"type": "value.null"}
		]}`,
		[]engine.Value{42.0, "hello", true, nil})
	expect_value_result(test, `{"type": "value.list", "items": []}`, []engine.Value{})
}

@(test)
array_items_are_tasks_resolved_in_order :: proc(test: ^testing.T) {
	expect_value_result(test,
		`{"type": "value.list", "items": [
			{"type": "number.sum", "left": {"type": "value.number", "value": 2}, "right": {"type": "value.number", "value": 3}},
			{"type": "guard.greater", "left": {"type": "value.number", "value": 10}, "right": {"type": "value.number", "value": 3}}
		]}`,
		[]engine.Value{5.0, true})
}

@(test)
object_of_literals_round_trips :: proc(test: ^testing.T) {
	expected := map[string]engine.Value {
		"name"   = "ruthless",
		"count"  = 3.0,
		"active" = true,
		"extra"  = nil,
	}
	defer delete(expected)
	expect_value_result(test,
		`{"type": "value.dictionary", "entries": {
			"name": {"type": "value.text", "value": "ruthless"},
			"count": {"type": "value.number", "value": 3},
			"active": {"type": "value.toggle", "value": true},
			"extra": {"type": "value.null"}
		}}`,
		expected)
}

@(test)
composites_nest :: proc(test: ^testing.T) {
	inner := map[string]engine.Value {
		"threshold" = 5.0,
	}
	defer delete(inner)
	expect_value_result(test,
		`{"type": "value.list", "items": [
			{"type": "value.list", "items": [{"type": "value.number", "value": 1}]},
			{"type": "value.dictionary", "entries": {"threshold": {"type": "value.number", "value": 5}}}
		]}`,
		[]engine.Value{[]engine.Value{1.0}, inner})
}

@(test)
rejects_array_items_that_are_not_an_array :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "value.list", "items": 5}`,
		"$", `The "items" field of "value.list" must be a list.`)
}

@(test)
rejects_object_entries_that_are_not_an_object :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "value.dictionary", "entries": []}`,
		"$", `The "entries" field of "value.dictionary" must be a dictionary.`)
}

@(test)
rejects_non_boolean_boolean_value :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "value.toggle", "value": 1}`,
		"$", `The "value" field of "value.toggle" must be true or false.`)
}

@(test)
reports_broken_array_item_with_path :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "value.list", "items": [
			{"type": "value.number", "value": 1},
			{"type": "frobnicate"}
		]}`,
		"$.items[1]", `Unknown task "frobnicate".`)
}

@(test)
reports_broken_object_entry_with_path :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "value.dictionary", "entries": {"broken": {"type": "frobnicate"}}}`,
		"$.entries.broken", `Unknown task "frobnicate".`)
}

@(test)
random_draws_from_a_computed_range :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	// min = 1, max = 2 + 4 = 6; the test host always answers the midpoint.
	value, run_error := pipeline(test, `{
		"type": "effect.random",
		"min": {"type": "value.number", "value": 1},
		"max": {"type": "number.sum", "left": {"type": "value.number", "value": 2}, "right": {"type": "value.number", "value": 4}}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expectf(test, engine.equal_values(value, 3.5), "expected 3.5, got %v", value)
}

@(test)
rejects_random_with_missing_bound :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "effect.random", "min": {"type": "value.number", "value": 1}}`,
		"$", `The "max" field of "effect.random" is missing.`)
}

@(test)
division_by_zero_is_an_error_not_a_crash :: proc(test: ^testing.T) {
	recorder: Recorder
	defer destroy_recorder(&recorder)

	// The zero arrives dynamically — a literal zero is caught at compile
	// time by the collapse pass (see the collapse suite).
	_, run_error := pipeline(test, `{
		"type": "number.quotient",
		"left": {"type": "value.number", "value": 1},
		"right": {"type": "context.get",
			"key": {"type": "value.text", "value": "missing"},
			"fallback": {"type": "value.number", "value": 0}}
	}`, &recorder)

	testing.expect_value(test, run_error, engine.Run_Error.Division_By_Zero)
}

// --- schema validation ---

@(test)
rejects_unknown_task_type :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "frobnicate"}`, "$", `Unknown task "frobnicate".`)
}

@(test)
rejects_invalid_json :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": `, "$", "not valid JSON")
}

@(test)
rejects_missing_field :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "number.sum", "left": {"type": "value.number", "value": 1}}`,
		"$", `The "right" field of "number.sum" is missing.`)
}

@(test)
rejects_unknown_field :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "value.noop", "extra": 1}`, "$", `Unknown field "extra" on "value.noop".`)
}

@(test)
rejects_wrong_field_type :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "value.number", "value": "ten"}`,
		"$", `The "value" field of "value.number" must be a number.`)
}

@(test)
rejects_ill_typed_operand_with_path :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "number.sum", "left": {"type": "effect.log", "message": "hi"}, "right": {"type": "value.number", "value": 1}}`,
		"$.left", `The "left" field of "number.sum" must produce a number, but "effect.log" produces null.`)
}

@(test)
rejects_non_boolean_condition_with_path :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "flow.conditional",
			"condition": {"type": "value.number", "value": 1},
			"on_pass": {"type": "value.noop"}}`,
		"$.condition", `The "condition" field of "flow.conditional" must produce a toggle, but "value.number" produces a number.`)
}

@(test)
rejects_ill_typed_list_element_with_path :: proc(test: ^testing.T) {
	expect_single_problem(test,
		`{"type": "logic.all", "conditions": [
			{"type": "guard.equal", "left": {"type": "value.number", "value": 1}, "right": {"type": "value.number", "value": 1}},
			{"type": "value.number", "value": 3}
		]}`,
		"$.conditions[1]", `Every "conditions" element of "logic.all" must produce a toggle, but this "value.number" produces a number.`)
}

@(test)
rejects_unknown_log_level :: proc(test: ^testing.T) {
	expect_single_problem(test, `{"type": "effect.log", "message": "hi", "level": "loud"}`,
		"$", `The "level" field of "effect.log" must be one of "debug", "info", "warning" or "error", not "loud".`)
}

@(test)
collects_every_problem_in_one_pass :: proc(test: ^testing.T) {
	// Three independent mistakes: the report must carry all three, in
	// document order — not just the first.
	source: string = `{
		"type": "flow.sequence",
		"steps": [
			{"type": "effect.log"},
			{"type": "frobnicate"},
			{"type": "value.number", "value": "ten"}
		]
	}`
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expect(test, !ok, "expected compile to fail")
	if ok {
		compiler.destroy_report(&report)
		engine.destroy(&program)
		return
	}
	defer compiler.destroy_report(&report)
	testing.expectf(test, len(report.problems) == 3, "expected three problems, got %v", report.problems)
	if len(report.problems) != 3 {
		return
	}
	testing.expect_value(test, report.problems[0].path, "$.steps[0]")
	testing.expect_value(test, report.problems[0].message, `The "message" field of "effect.log" is missing.`)
	testing.expect_value(test, report.problems[1].path, "$.steps[1]")
	testing.expect_value(test, report.problems[1].message, `Unknown task "frobnicate".`)
	testing.expect_value(test, report.problems[2].path, "$.steps[2]")
	testing.expect_value(test, report.problems[2].message, `The "value" field of "value.number" must be a number.`)
}

@(test)
one_mistake_reads_as_one_problem :: proc(test: ^testing.T) {
	// The inner sum is broken, so its parent must not pile on with a second
	// complaint about what the inner sum produces.
	expect_single_problem(test,
		`{"type": "number.sum",
			"left": {"type": "number.sum", "left": {"type": "value.number", "value": 1}},
			"right": {"type": "value.number", "value": 2}}`,
		"$.left", `The "right" field of "number.sum" is missing.`)
}

@(test)
poisoned_operands_stay_silent_in_type_checks :: proc(test: ^testing.T) {
	// An unknown task can't say what it produces; the parent's type
	// check must stay quiet rather than guess.
	expect_single_problem(test,
		`{"type": "number.sum",
			"left": {"type": "frobnicate"},
			"right": {"type": "value.number", "value": 2}}`,
		"$.left", `Unknown task "frobnicate".`)
}
