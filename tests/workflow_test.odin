package tests

// The workflow-task suite: dynamic .Any assignability, the context
// tasks, get, replace, reduce, and the codec tasks. Every test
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
		"type": "number.sum",
		"left": {"type": "flow.conditional",
			"condition": {"type": "value.toggle", "value": true},
			"on_pass": {"type": "value.number", "value": 2},
			"on_fail": {"type": "value.text", "value": "x"}},
		"right": {"type": "value.number", "value": 3}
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
		"type": "number.sum",
		"left": {"type": "context.get",
			"key": {"type": "value.text", "value": "missing"},
			"fallback": {"type": "value.text", "value": "x"}},
		"right": {"type": "value.number", "value": 3}
	}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- context tasks ---

@(test)
context_set_then_get_round_trips :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "flow.sequence", "steps": [
			{"type": "context.set",
				"key": {"type": "value.text", "value": "greeting"},
				"value": {"type": "value.text", "value": "hello"}},
			{"type": "context.get", "key": {"type": "value.text", "value": "greeting"}}
		]}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "hello")
}

@(test)
context_get_missing_key_resolves_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "context.get",
		"key": {"type": "value.text", "value": "absent"},
		"fallback": {"type": "value.number", "value": 7}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 7)

	bare, bare_error := run_source(test, `{
		"type": "context.get", "key": {"type": "value.text", "value": "absent"}}`)
	testing.expect_value(test, bare_error, engine.Run_Error.None)
	testing.expect(test, bare == nil, "a missing key without fallback is null")
}

@(test)
context_set_rejects_static_reserved_key :: proc(test: ^testing.T) {
	expect_problem(test, `{
		"type": "context.set",
		"key": {"type": "value.text", "value": "$callback.element"},
		"value": {"type": "value.number", "value": 1}}`, "reserved")
}

@(test)
context_set_rejects_computed_reserved_key_at_run_time :: proc(test: ^testing.T) {
	// The key is computed (a conditional), so validation cannot see it;
	// the engine catches it while running.
	_, run_error := run_source(test, `{
		"type": "context.set",
		"key": {"type": "flow.conditional",
			"condition": {"type": "value.toggle", "value": true},
			"on_pass": {"type": "value.text", "value": "$sneaky"},
			"on_fail": {"type": "value.text", "value": "fine"}},
		"value": {"type": "value.number", "value": 1}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Reserved_Key)
}

@(test)
context_exists_and_type_answer :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "flow.sequence", "steps": [
			{"type": "context.set",
				"key": {"type": "value.text", "value": "count"},
				"value": {"type": "value.number", "value": 3}},
			{"type": "context.type", "key": {"type": "value.text", "value": "count"}}
		]}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "number")

	missing, missing_error := run_source(test, `{
		"type": "context.type", "key": {"type": "value.text", "value": "absent"}}`)
	testing.expect_value(test, missing_error, engine.Run_Error.None)
	testing.expect_value(test, missing.(string), "missing")

	absent, absent_error := run_source(test, `{
		"type": "context.exists", "key": {"type": "value.text", "value": "absent"}}`)
	testing.expect_value(test, absent_error, engine.Run_Error.None)
	testing.expect_value(test, absent.(bool), false)
}

// --- get: path access ---

@(test)
get_walks_objects_and_arrays :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "value.get",
		"value": {"type": "value.dictionary", "entries": {
			"items": {"type": "value.list", "items": [
				{"type": "value.number", "value": 10},
				{"type": "value.dictionary", "entries": {"name": {"type": "value.text", "value": "found"}}}
			]}}},
		"path": {"type": "value.text", "value": "items.1.name"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "found")
}

@(test)
get_misses_resolve_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "value.get",
		"value": {"type": "value.dictionary", "entries": {"present": {"type": "value.number", "value": 1}}},
		"path": {"type": "value.text", "value": "absent.deeper"},
		"fallback": {"type": "value.text", "value": "safe"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	bare, bare_error := run_source(test, `{
		"type": "value.get",
		"value": {"type": "value.number", "value": 5},
		"path": {"type": "value.text", "value": "anything"}}`)
	testing.expect_value(test, bare_error, engine.Run_Error.None)
	testing.expect(test, bare == nil, "a miss without fallback is null")
}

@(test)
get_accepts_segment_arrays_for_dotted_keys :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "value.get",
		"value": {"type": "value.dictionary", "entries": {"weird.key": {"type": "value.number", "value": 9}}},
		"path": {"type": "value.list", "items": [{"type": "value.text", "value": "weird.key"}]}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 9)
}

// --- replace ---

@(test)
replace_first_occurrence_by_default :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "text.replace",
		"text": {"type": "value.text", "value": "a-a-a"},
		"match": {"type": "value.text", "value": "a"},
		"replacement": {"type": "value.text", "value": "b"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-a-a")
}

@(test)
replace_every_occurrence_with_all :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "text.replace",
		"text": {"type": "value.text", "value": "a-a-a"},
		"match": {"type": "value.text", "value": "a"},
		"replacement": {"type": "value.text", "value": "b"},
		"all": true}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-b-b")
}

@(test)
replace_builds_urls :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "text.replace",
		"text": {"type": "value.text", "value": "https://api.github.com/users/{user}/events"},
		"match": {"type": "value.text", "value": "{user}"},
		"replacement": {"type": "value.text", "value": "cklmercer"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "https://api.github.com/users/cklmercer/events")
}

// --- reduce ---

@(test)
reduce_sums_a_list :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "list.reduce",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 1},
			{"type": "value.number", "value": 2},
			{"type": "value.number", "value": 3}]},
		"initial": {"type": "value.number", "value": 0},
		"callback": {"type": "number.sum",
			"left": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.accumulator"}},
			"right": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 6)
}

@(test)
reduce_nested_callbacks_reach_parents_without_polluting :: proc(test: ^testing.T) {
	// Outer elements 10 and 20; inner elements 1 and 2. Every inner step adds
	// parent.element + element, so: (10+1) + (10+2) + (20+1) + (20+2) = 66.
	value, run_error := run_source(test, `{
		"type": "list.reduce",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 10},
			{"type": "value.number", "value": 20}]},
		"initial": {"type": "value.number", "value": 0},
		"callback": {"type": "list.reduce",
			"list": {"type": "value.list", "items": [
				{"type": "value.number", "value": 1},
				{"type": "value.number", "value": 2}]},
			"initial": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.accumulator"}},
			"callback": {"type": "number.sum",
				"left": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.accumulator"}},
				"right": {"type": "number.sum",
					"left": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.parent.element"}},
					"right": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 66)
}

@(test)
reduce_exposes_index :: proc(test: ^testing.T) {
	// Sum of indices over three elements: 0 + 1 + 2 = 3.
	value, run_error := run_source(test, `{
		"type": "list.reduce",
		"list": {"type": "value.list", "items": [
			{"type": "value.text", "value": "a"},
			{"type": "value.text", "value": "b"},
			{"type": "value.text", "value": "c"}]},
		"initial": {"type": "value.number", "value": 0},
		"callback": {"type": "number.sum",
			"left": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.accumulator"}},
			"right": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.index"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 3)
}

@(test)
reduce_rejects_a_non_array_list :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "list.reduce",
		"list": {"type": "context.get", "key": {"type": "value.text", "value": "absent"}},
		"initial": {"type": "value.number", "value": 0},
		"callback": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.accumulator"}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- codec ---

@(test)
json_parse_reads_structured_text :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "value.get",
		"value": {"type": "codec.json_parse",
			"text": {"type": "value.text", "value": "{\"items\": [{\"kind\": \"PushEvent\"}]}"}},
		"path": {"type": "value.text", "value": "items.0.kind"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "PushEvent")
}

@(test)
json_parse_failure_resolves_fallback_then_errors :: proc(test: ^testing.T) {
	// The broken text arrives dynamically — a static one is caught at
	// compile time by the collapse pass.
	BROKEN_TEXT :: `{"type": "context.get",
		"key": {"type": "value.text", "value": "missing"},
		"fallback": {"type": "value.text", "value": "not json at all {"}}`
	value, run_error := run_source(test, `{
		"type": "codec.json_parse",
		"text": ` + BROKEN_TEXT + `,
		"fallback": {"type": "value.text", "value": "safe"}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	_, bare_error := run_source(test, `{
		"type": "codec.json_parse",
		"text": ` + BROKEN_TEXT + `}`)
	testing.expect_value(test, bare_error, engine.Run_Error.Parse_Failed)
}

@(test)
json_print_is_deterministic :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "codec.json_print",
		"value": {"type": "value.dictionary", "entries": {
			"zebra": {"type": "value.number", "value": 1},
			"apple": {"type": "value.text", "value": "a\"b"},
			"flag": {"type": "value.toggle", "value": true},
			"nothing": {"type": "value.null"},
			"items": {"type": "value.list", "items": [{"type": "value.number", "value": 2}]}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), `{"apple":"a\"b","flag":true,"items":[2],"nothing":null,"zebra":1}`)
}
