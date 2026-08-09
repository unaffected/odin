package tests

// The workflow-component suite: dynamic .Any assignability, the context
// components, get, replace, reduce, and the codec components. Every test
// runs the full production pipeline: compile schema -> encode -> load
// binary -> run.

import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

// Full pipeline against the given host. Returned values are deep-cloned
// into the temp allocator so the caller never dangles.
@(private = "file")
run_with_host :: proc(
	test: ^testing.T,
	source: string,
	host: engine.Host,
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

	value, run_error = engine.run(&loaded, host)
	value = engine.clone_value(value, context.temp_allocator)
	return
}

@(private = "file")
run_source :: proc(
	test: ^testing.T,
	source: string,
	location := #caller_location,
) -> (value: engine.Value, run_error: engine.Run_Error) {
	return run_with_host(test, source, engine.Host{}, location)
}

// The schema must fail compilation with a problem mentioning fragment.
@(private = "file")
expect_problem :: proc(test: ^testing.T, source: string, fragment: string, location := #caller_location) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expect(test, !ok, "expected compile to fail", loc = location)
	if ok {
		compiler.destroy_report(&report)
		engine.destroy(&program)
		return
	}
	defer compiler.destroy_report(&report)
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
			"condition": {"type": "toggle", "value": true},
			"on_pass": {"type": "number", "value": 2},
			"on_fail": {"type": "text", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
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
			"key": {"type": "text", "value": "missing"},
			"fallback": {"type": "text", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- context components ---

@(test)
context_set_then_get_round_trips :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "text", "value": "greeting"},
				"value": {"type": "text", "value": "hello"}},
			{"type": "context_get", "key": {"type": "text", "value": "greeting"}}
		]}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "hello")
}

@(test)
context_get_missing_key_resolves_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "context_get",
		"key": {"type": "text", "value": "absent"},
		"fallback": {"type": "number", "value": 7}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 7)

	bare, bare_error := run_source(test, `{
		"type": "context_get", "key": {"type": "text", "value": "absent"}}`)
	testing.expect_value(test, bare_error, engine.Run_Error.None)
	testing.expect(test, bare == nil, "a missing key without fallback is null")
}

@(test)
context_set_rejects_static_reserved_key :: proc(test: ^testing.T) {
	expect_problem(test, `{
		"type": "context_set",
		"key": {"type": "text", "value": "$callback.element"},
		"value": {"type": "number", "value": 1}}`, "reserved")
}

@(test)
context_set_rejects_computed_reserved_key_at_run_time :: proc(test: ^testing.T) {
	// The key is computed (a conditional), so validation cannot see it;
	// the engine catches it while running.
	_, run_error := run_source(test, `{
		"type": "context_set",
		"key": {"type": "conditional",
			"condition": {"type": "toggle", "value": true},
			"on_pass": {"type": "text", "value": "$sneaky"},
			"on_fail": {"type": "text", "value": "fine"}},
		"value": {"type": "number", "value": 1}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Reserved_Key)
}

@(test)
context_exists_and_type_answer :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "text", "value": "count"},
				"value": {"type": "number", "value": 3}},
			{"type": "context_type", "key": {"type": "text", "value": "count"}}
		]}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "number")

	missing, missing_error := run_source(test, `{
		"type": "context_type", "key": {"type": "text", "value": "absent"}}`)
	testing.expect_value(test, missing_error, engine.Run_Error.None)
	testing.expect_value(test, missing.(string), "missing")

	absent, absent_error := run_source(test, `{
		"type": "context_exists", "key": {"type": "text", "value": "absent"}}`)
	testing.expect_value(test, absent_error, engine.Run_Error.None)
	testing.expect_value(test, absent.(bool), false)
}

// --- get: path access ---

@(test)
get_walks_objects_and_arrays :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "dictionary", "entries": {
			"items": {"type": "list", "items": [
				{"type": "number", "value": 10},
				{"type": "dictionary", "entries": {"name": {"type": "text", "value": "found"}}}
			]}}},
		"path": {"type": "text", "value": "items.1.name"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "found")
}

@(test)
get_misses_resolve_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "dictionary", "entries": {"present": {"type": "number", "value": 1}}},
		"path": {"type": "text", "value": "absent.deeper"},
		"fallback": {"type": "text", "value": "safe"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	bare, bare_error := run_source(test, `{
		"type": "get",
		"value": {"type": "number", "value": 5},
		"path": {"type": "text", "value": "anything"}}`)
	testing.expect_value(test, bare_error, engine.Run_Error.None)
	testing.expect(test, bare == nil, "a miss without fallback is null")
}

@(test)
get_accepts_segment_arrays_for_dotted_keys :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "dictionary", "entries": {"weird.key": {"type": "number", "value": 9}}},
		"path": {"type": "list", "items": [{"type": "text", "value": "weird.key"}]}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 9)
}

// --- replace ---

@(test)
replace_first_occurrence_by_default :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "text", "value": "a-a-a"},
		"match": {"type": "text", "value": "a"},
		"replacement": {"type": "text", "value": "b"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-a-a")
}

@(test)
replace_every_occurrence_with_all :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "text", "value": "a-a-a"},
		"match": {"type": "text", "value": "a"},
		"replacement": {"type": "text", "value": "b"},
		"all": true}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-b-b")
}

@(test)
replace_builds_urls :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "text", "value": "https://api.github.com/users/{user}/events"},
		"match": {"type": "text", "value": "{user}"},
		"replacement": {"type": "text", "value": "cklmercer"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "https://api.github.com/users/cklmercer/events")
}

// --- reduce ---

@(test)
reduce_sums_a_list :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "list", "items": [
			{"type": "number", "value": 1},
			{"type": "number", "value": 2},
			{"type": "number", "value": 3}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "text", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "text", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 6)
}

@(test)
reduce_nested_callbacks_reach_parents_without_polluting :: proc(test: ^testing.T) {
	// Outer elements 10 and 20; inner elements 1 and 2. Every inner step adds
	// parent.element + element, so: (10+1) + (10+2) + (20+1) + (20+2) = 66.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "list", "items": [
			{"type": "number", "value": 10},
			{"type": "number", "value": 20}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "reduce",
			"list": {"type": "list", "items": [
				{"type": "number", "value": 1},
				{"type": "number", "value": 2}]},
			"initial": {"type": "context_get", "key": {"type": "text", "value": "$callback.accumulator"}},
			"callback": {"type": "sum",
				"left": {"type": "context_get", "key": {"type": "text", "value": "$callback.accumulator"}},
				"right": {"type": "sum",
					"left": {"type": "context_get", "key": {"type": "text", "value": "$callback.parent.element"}},
					"right": {"type": "context_get", "key": {"type": "text", "value": "$callback.element"}}}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 66)
}

@(test)
reduce_exposes_index :: proc(test: ^testing.T) {
	// Sum of indices over three elements: 0 + 1 + 2 = 3.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "list", "items": [
			{"type": "text", "value": "a"},
			{"type": "text", "value": "b"},
			{"type": "text", "value": "c"}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "text", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "text", "value": "$callback.index"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 3)
}

@(test)
reduce_rejects_a_non_array_list :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "context_get", "key": {"type": "text", "value": "absent"}},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "context_get", "key": {"type": "text", "value": "$callback.accumulator"}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- codec ---

@(test)
json_parse_reads_structured_text :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "json_parse",
			"text": {"type": "text", "value": "{\"items\": [{\"kind\": \"PushEvent\"}]}"}},
		"path": {"type": "text", "value": "items.0.kind"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "PushEvent")
}

@(test)
json_parse_failure_resolves_fallback_then_errors :: proc(test: ^testing.T) {
	// The broken text arrives dynamically — a static one is caught at
	// compile time by the collapse pass.
	BROKEN_TEXT :: `{"type": "context_get",
		"key": {"type": "text", "value": "missing"},
		"fallback": {"type": "text", "value": "not json at all {"}}`
	value, run_error := run_source(test, `{
		"type": "json_parse",
		"text": ` + BROKEN_TEXT + `,
		"fallback": {"type": "text", "value": "safe"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	_, bare_error := run_source(test, `{
		"type": "json_parse",
		"text": ` + BROKEN_TEXT + `}`)
	testing.expect_value(test, bare_error, engine.Run_Error.Parse_Failed)
}

@(test)
json_print_is_deterministic :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "json_print",
		"value": {"type": "dictionary", "entries": {
			"zebra": {"type": "number", "value": 1},
			"apple": {"type": "text", "value": "a\"b"},
			"flag": {"type": "toggle", "value": true},
			"nothing": {"type": "null"},
			"items": {"type": "list", "items": [{"type": "number", "value": 2}]}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), `{"apple":"a\"b","flag":true,"items":[2],"nothing":null,"zebra":1}`)
}
