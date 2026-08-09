package compiler

// The workflow-component suite: dynamic .Any assignability, the context
// components, get, replace, reduce, and the codec components. Every test
// runs the full production pipeline: compile blueprint -> encode -> load
// binary -> run.

import "core:strings"
import "core:testing"

import "../machine"

// Full pipeline against the given host. Returned values are deep-cloned
// into the temp allocator so the caller never dangles.
@(private = "file")
run_with_host :: proc(
	test: ^testing.T,
	source: string,
	host: machine.Host,
	location := #caller_location,
) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer machine.destroy(&program)

	binary := machine.encode(program)
	defer delete(binary)

	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None, loc = location)
	if load_error != .None {
		return nil, .None
	}
	defer machine.destroy(&loaded)

	value, run_error = machine.run(&loaded, host)
	value = machine.clone_value(value, context.temp_allocator)
	return
}

@(private = "file")
run_source :: proc(
	test: ^testing.T,
	source: string,
	location := #caller_location,
) -> (value: machine.Value, run_error: machine.Run_Error) {
	return run_with_host(test, source, machine.Host{}, location)
}

// The blueprint must fail compilation with a problem mentioning fragment.
@(private = "file")
expect_problem :: proc(test: ^testing.T, source: string, fragment: string, location := #caller_location) {
	program, report, ok := compile(transmute([]byte)source)
	testing.expect(test, !ok, "expected compile to fail", loc = location)
	if ok {
		destroy_report(&report)
		machine.destroy(&program)
		return
	}
	defer destroy_report(&report)
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, fragment) {
			found = true
		}
	}
	testing.expectf(test, found, "no problem mentions %q in %v", fragment, report.problems, loc = location)
}

// --- .Any is bidirectionally assignable ---

@(test)
any_actual_feeds_typed_input :: proc(test: ^testing.T) {
	// A conditional whose branches disagree outputs .Any; sum must accept it
	// at author time and load time, and the value re-checks at run time.
	value, run_error := run_source(test, `{
		"type": "sum",
		"left": {"type": "conditional",
			"condition": {"type": "boolean", "value": true},
			"on_pass": {"type": "number", "value": 2},
			"on_fail": {"type": "string", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 5)
}

@(test)
any_actual_still_fails_at_run_time_when_wrong :: proc(test: ^testing.T) {
	// A dynamic .Any value that turns out to be a string: compiles, loads,
	// and then the run-time operand check catches it. (A static wrong value
	// is caught earlier, by the collapse pass.)
	_, run_error := run_source(test, `{
		"type": "sum",
		"left": {"type": "context_get",
			"key": {"type": "string", "value": "missing"},
			"fallback": {"type": "string", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, machine.Run_Error.Type_Mismatch)
}

// --- context components ---

@(test)
context_set_then_get_round_trips :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "string", "value": "greeting"},
				"value": {"type": "string", "value": "hello"}},
			{"type": "context_get", "key": {"type": "string", "value": "greeting"}}
		]}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "hello")
}

@(test)
context_get_missing_key_resolves_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "context_get",
		"key": {"type": "string", "value": "absent"},
		"fallback": {"type": "number", "value": 7}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 7)

	bare, bare_error := run_source(test, `{
		"type": "context_get", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, bare_error, machine.Run_Error.None)
	testing.expect(test, bare == nil, "a missing key without fallback is null")
}

@(test)
context_set_rejects_static_reserved_key :: proc(test: ^testing.T) {
	expect_problem(test, `{
		"type": "context_set",
		"key": {"type": "string", "value": "$callback.element"},
		"value": {"type": "number", "value": 1}}`, "reserved")
}

@(test)
context_set_rejects_computed_reserved_key_at_run_time :: proc(test: ^testing.T) {
	// The key is computed (a conditional), so validation cannot see it;
	// the machine catches it while running.
	_, run_error := run_source(test, `{
		"type": "context_set",
		"key": {"type": "conditional",
			"condition": {"type": "boolean", "value": true},
			"on_pass": {"type": "string", "value": "$sneaky"},
			"on_fail": {"type": "string", "value": "fine"}},
		"value": {"type": "number", "value": 1}}`)
	testing.expect_value(test, run_error, machine.Run_Error.Reserved_Key)
}

@(test)
context_exists_and_type_answer :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "string", "value": "count"},
				"value": {"type": "number", "value": 3}},
			{"type": "context_type", "key": {"type": "string", "value": "count"}}
		]}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "number")

	missing, missing_error := run_source(test, `{
		"type": "context_type", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, missing_error, machine.Run_Error.None)
	testing.expect_value(test, missing.(string), "missing")

	absent, absent_error := run_source(test, `{
		"type": "context_exists", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, absent_error, machine.Run_Error.None)
	testing.expect_value(test, absent.(bool), false)
}

// --- get: path access ---

@(test)
get_walks_objects_and_arrays :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {
			"items": {"type": "array", "items": [
				{"type": "number", "value": 10},
				{"type": "object", "entries": {"name": {"type": "string", "value": "found"}}}
			]}}},
		"path": {"type": "string", "value": "items.1.name"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "found")
}

@(test)
get_misses_resolve_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {"present": {"type": "number", "value": 1}}},
		"path": {"type": "string", "value": "absent.deeper"},
		"fallback": {"type": "string", "value": "safe"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	bare, bare_error := run_source(test, `{
		"type": "get",
		"value": {"type": "number", "value": 5},
		"path": {"type": "string", "value": "anything"}}`)
	testing.expect_value(test, bare_error, machine.Run_Error.None)
	testing.expect(test, bare == nil, "a miss without fallback is null")
}

@(test)
get_accepts_segment_arrays_for_dotted_keys :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {"weird.key": {"type": "number", "value": 9}}},
		"path": {"type": "array", "items": [{"type": "string", "value": "weird.key"}]}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 9)
}

// --- replace ---

@(test)
replace_first_occurrence_by_default :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "a-a-a"},
		"match": {"type": "string", "value": "a"},
		"replacement": {"type": "string", "value": "b"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-a-a")
}

@(test)
replace_every_occurrence_with_all :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "a-a-a"},
		"match": {"type": "string", "value": "a"},
		"replacement": {"type": "string", "value": "b"},
		"all": true}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-b-b")
}

@(test)
replace_builds_urls :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "https://api.github.com/users/{user}/events"},
		"match": {"type": "string", "value": "{user}"},
		"replacement": {"type": "string", "value": "cklmercer"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "https://api.github.com/users/cklmercer/events")
}

// --- reduce ---

@(test)
reduce_sums_a_list :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "number", "value": 1},
			{"type": "number", "value": 2},
			{"type": "number", "value": 3}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 6)
}

@(test)
reduce_nested_callbacks_reach_parents_without_polluting :: proc(test: ^testing.T) {
	// Outer elements 10 and 20; inner elements 1 and 2. Every inner step adds
	// parent.element + element, so: (10+1) + (10+2) + (20+1) + (20+2) = 66.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "number", "value": 10},
			{"type": "number", "value": 20}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "reduce",
			"list": {"type": "array", "items": [
				{"type": "number", "value": 1},
				{"type": "number", "value": 2}]},
			"initial": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"callback": {"type": "sum",
				"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
				"right": {"type": "sum",
					"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.parent.element"}},
					"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.element"}}}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 66)
}

@(test)
reduce_exposes_index :: proc(test: ^testing.T) {
	// Sum of indices over three elements: 0 + 1 + 2 = 3.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "string", "value": "a"},
			{"type": "string", "value": "b"},
			{"type": "string", "value": "c"}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.index"}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 3)
}

@(test)
reduce_rejects_a_non_array_list :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "context_get", "key": {"type": "string", "value": "absent"}},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.Type_Mismatch)
}

// --- codec ---

@(test)
json_parse_reads_structured_text :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "json_parse",
			"text": {"type": "string", "value": "{\"items\": [{\"kind\": \"PushEvent\"}]}"}},
		"path": {"type": "string", "value": "items.0.kind"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "PushEvent")
}

@(test)
json_parse_failure_resolves_fallback_then_errors :: proc(test: ^testing.T) {
	// The broken text arrives dynamically — a static one is caught at
	// compile time by the collapse pass.
	BROKEN_TEXT :: `{"type": "context_get",
		"key": {"type": "string", "value": "missing"},
		"fallback": {"type": "string", "value": "not json at all {"}}`
	value, run_error := run_source(test, `{
		"type": "json_parse",
		"text": ` + BROKEN_TEXT + `,
		"fallback": {"type": "string", "value": "safe"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	_, bare_error := run_source(test, `{
		"type": "json_parse",
		"text": ` + BROKEN_TEXT + `}`)
	testing.expect_value(test, bare_error, machine.Run_Error.Parse_Failed)
}

@(test)
json_print_is_deterministic :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "json_print",
		"value": {"type": "object", "entries": {
			"zebra": {"type": "number", "value": 1},
			"apple": {"type": "string", "value": "a\"b"},
			"flag": {"type": "boolean", "value": true},
			"nothing": {"type": "null"},
			"items": {"type": "array", "items": [{"type": "number", "value": 2}]}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), `{"apple":"a\"b","flag":true,"items":[2],"nothing":null,"zebra":1}`)
}
