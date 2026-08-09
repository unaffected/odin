package tests

// List kernel primitives: the iteration family (map, filter, each) and
// the structural predicates (sorted, unique, contains_all, contains_any,
// value.in_set, value.empty/not_empty). Every test runs the full
// production pipeline: compile schema -> encode -> load binary -> run.

import "core:fmt"
import "core:testing"

import "../compiler"
import "../engine"

// Compiles, encodes, loads, and runs source against a fresh context,
// returning the run result. Full pipeline, no shortcuts.
@(private = "file")
run_source :: proc(
	test: ^testing.T,
	source: string,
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
	testing.expect_value(test, encode_error, engine.Load_Error.None, loc = location)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None, loc = location)
	if load_error != .None {
		delete(binary)
		return nil, .None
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
	return
}

@(private = "file")
run_toggle :: proc(test: ^testing.T, source: string, location := #caller_location) -> bool {
	value, run_error := run_source(test, source, location)
	testing.expect_value(test, run_error, engine.Run_Error.None, loc = location)
	result, is_toggle := value.(bool)
	testing.expect(test, is_toggle, loc = location)
	return result
}

// --- map ---

@(test)
map_transforms_every_element_in_order :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "list.map",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 1},
			{"type": "value.number", "value": 2},
			{"type": "value.number", "value": 3}]},
		"callback": {"type": "number.sum",
			"left": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}},
			"right": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	elements, is_list := value.([]engine.Value)
	testing.expect(test, is_list)
	testing.expect_value(test, len(elements), 3)
	testing.expect_value(test, elements[0].(f64), 2)
	testing.expect_value(test, elements[1].(f64), 4)
	testing.expect_value(test, elements[2].(f64), 6)
}

@(test)
map_exposes_index :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "list.map",
		"list": {"type": "value.list", "items": [
			{"type": "value.text", "value": "a"},
			{"type": "value.text", "value": "b"}]},
		"callback": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.index"}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	elements, is_list := value.([]engine.Value)
	testing.expect(test, is_list)
	testing.expect_value(test, elements[0].(f64), 0)
	testing.expect_value(test, elements[1].(f64), 1)
}

@(test)
map_rejects_a_non_array_list :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "list.map",
		"list": {"type": "context.get", "key": {"type": "value.text", "value": "absent"}},
		"callback": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- filter ---

@(test)
filter_keeps_elements_whose_callback_is_true :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "list.filter",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 1},
			{"type": "value.number", "value": 2},
			{"type": "value.number", "value": 3},
			{"type": "value.number", "value": 4}]},
		"callback": {"type": "number.even",
			"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	elements, is_list := value.([]engine.Value)
	testing.expect(test, is_list)
	testing.expect_value(test, len(elements), 2)
	testing.expect_value(test, elements[0].(f64), 2)
	testing.expect_value(test, elements[1].(f64), 4)
}

@(test)
filter_rejects_a_non_toggle_callback_output :: proc(test: ^testing.T) {
	// The callback field statically requires Toggle output, so a literal
	// non-toggle callback (e.g. value.number) is caught at compile time —
	// see any_actual_still_fails_at_run_time_when_wrong in workflow_test.odin
	// for the same trick. context.get's output types .Any (dynamically
	// assignable to Toggle at author time), so this compiles, but it
	// actually resolves to a number at run time: the run-time operand
	// check then catches it. (A pure, foldable callback like a
	// statically-true flow.conditional collapses at compile time instead
	// of surviving to a run — context.get is impure, so it never folds.)
	_, run_error := run_source(test, `{
		"type": "list.filter",
		"list": {"type": "value.list", "items": [{"type": "value.number", "value": 1}]},
		"callback": {"type": "context.get",
			"key": {"type": "value.text", "value": "absent"},
			"fallback": {"type": "value.number", "value": 1}}}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- each ---

@(test)
each_is_true_when_every_callback_output_is_true :: proc(test: ^testing.T) {
	testing.expect_value(test, run_toggle(test, `{
		"type": "list.each",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 2},
			{"type": "value.number", "value": 4}]},
		"callback": {"type": "number.even",
			"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}`), true)
}

@(test)
each_is_false_when_any_callback_output_is_false :: proc(test: ^testing.T) {
	testing.expect_value(test, run_toggle(test, `{
		"type": "list.each",
		"list": {"type": "value.list", "items": [
			{"type": "value.number", "value": 2},
			{"type": "value.number", "value": 3}]},
		"callback": {"type": "number.even",
			"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}}}`), false)
}

// Element-wise validate.rule callbacks collect ONE finding per failing
// element, not just the first: each resolves every element with no early
// exit. The finding's path is built at run time as "items.<index>" via
// text.replace over a placeholder, with the index rendered to text by
// codec.json_print — the kernel's only route from a number to text,
// confirmed against workflow_test.odin's json_print_is_deterministic
// (json_print(1) == "1", no decimal point). This proves indexed paths are
// buildable from existing kernel primitives alone; no new task or Kind
// was needed.
@(test)
each_resolves_every_element_and_collects_indexed_findings :: proc(test: ^testing.T) {
	source := `{
		"type": "list.each",
		"list": {"type": "context.get", "key": {"type": "value.text", "value": "items"}},
		"callback": {"type": "validate.rule",
			"check": {"type": "number.positive",
				"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}}},
			"path": {"type": "text.replace",
				"text": {"type": "value.text", "value": "items.N"},
				"match": {"type": "value.text", "value": "N"},
				"replacement": {"type": "codec.json_print",
					"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.index"}}}},
			"rule": "positive"}}`

	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["items"] = []engine.Value{f64(1), f64(-2), f64(3), f64(-4)}
	running, program, result, run_error := run_with_context(test, source, seed)
	defer destroy_run(&running, &program)

	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, result.(bool), false)
	testing.expect_value(test, len(running.findings), 2)
	testing.expect_value(test, running.findings[0].path, "items.1")
	testing.expect_value(test, running.findings[0].rule, "positive")
	testing.expect_value(test, running.findings[1].path, "items.3")
	testing.expect_value(test, running.findings[1].rule, "positive")
}

// --- sorted ---

@(private = "file")
SORTED_ROWS := []struct {
	items:     string,
	direction: string,
	expected:  bool,
} {
	{"[]", "ascending", true},
	{"[]", "descending", true},
	{`[{"type": "value.number", "value": 1}]`, "ascending", true},
	{`[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 3}]`, "ascending", true},
	{`[{"type": "value.number", "value": 3}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 1}]`, "ascending", false},
	{`[{"type": "value.number", "value": 3}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 1}]`, "descending", true},
	{`[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}]`, "ascending", true},
	{`[{"type": "value.text", "value": "a"}, {"type": "value.text", "value": "b"}, {"type": "value.text", "value": "c"}]`, "ascending", true},
	{`[{"type": "value.text", "value": "c"}, {"type": "value.text", "value": "b"}, {"type": "value.text", "value": "a"}]`, "ascending", false},
	{`[{"type": "value.text", "value": "c"}, {"type": "value.text", "value": "b"}, {"type": "value.text", "value": "a"}]`, "descending", true},
}

@(test)
sorted_tests_homogeneous_order :: proc(test: ^testing.T) {
	for row in SORTED_ROWS {
		source := fmt.tprintf(
			`{{"type": "list.sorted", "list": {{"type": "value.list", "items": %s}}, "direction": %q}}`,
			row.items,
			row.direction,
		)
		testing.expectf(
			test,
			run_toggle(test, source) == row.expected,
			"list.sorted(%s, %q): expected %v",
			row.items,
			row.direction,
			row.expected,
		)
	}
}

// A list literal with mixed or non-orderable element types is provably
// wrong at author time — the compiler's collapse pass pre-folds a pure,
// constant .Sorted node and rejects the ship with collapse_failure rather
// than letting it reach a run. To exercise the run-time Type_Mismatch path
// instead, the list is read through context.get (impure, so the node
// cannot be folded) with a fallback that supplies the ill-typed literal.

@(test)
sorted_rejects_mixed_types :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "list.sorted",
		"list": {"type": "context.get",
			"key": {"type": "value.text", "value": "absent"},
			"fallback": {"type": "value.list", "items": [
				{"type": "value.number", "value": 1},
				{"type": "value.text", "value": "a"}]}},
		"direction": "ascending"}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

@(test)
sorted_rejects_a_list_of_toggles :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "list.sorted",
		"list": {"type": "context.get",
			"key": {"type": "value.text", "value": "absent"},
			"fallback": {"type": "value.list", "items": [
				{"type": "value.toggle", "value": true},
				{"type": "value.toggle", "value": false}]}},
		"direction": "ascending"}`)
	testing.expect_value(test, run_error, engine.Run_Error.Type_Mismatch)
}

// --- unique ---

@(private = "file")
UNIQUE_ROWS := []struct {
	items:    string,
	expected: bool,
} {
	{"[]", true},
	{`[{"type": "value.number", "value": 1}]`, true},
	{`[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 3}]`, true},
	{`[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 1}]`, false},
	{`[{"type": "value.text", "value": "a"}, {"type": "value.text", "value": "a"}]`, false},
	{`[{"type": "value.number", "value": 1}, {"type": "value.text", "value": "1"}]`, true},
}

@(test)
unique_tests_absence_of_deep_equal_pairs :: proc(test: ^testing.T) {
	for row in UNIQUE_ROWS {
		source := fmt.tprintf(`{{"type": "list.unique", "list": {{"type": "value.list", "items": %s}}}}`, row.items)
		testing.expectf(test, run_toggle(test, source) == row.expected, "list.unique(%s): expected %v", row.items, row.expected)
	}
}

// --- contains_all / contains_any ---

@(test)
contains_all_requires_every_value_present :: proc(test: ^testing.T) {
	list := `{"type": "value.list", "items": [
		{"type": "value.number", "value": 1},
		{"type": "value.number", "value": 2},
		{"type": "value.number", "value": 3}]}`

	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_all", "list": %s, "values": {{"type": "value.list", "items": [{{"type": "value.number", "value": 1}}, {{"type": "value.number", "value": 2}}]}}}}`,
		list,
	)), true)

	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_all", "list": %s, "values": {{"type": "value.list", "items": [{{"type": "value.number", "value": 1}}, {{"type": "value.number", "value": 4}}]}}}}`,
		list,
	)), false)

	// Empty values: vacuously true.
	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_all", "list": %s, "values": {{"type": "value.list", "items": []}}}}`,
		list,
	)), true)
}

@(test)
contains_any_requires_at_least_one_value_present :: proc(test: ^testing.T) {
	list := `{"type": "value.list", "items": [
		{"type": "value.number", "value": 1},
		{"type": "value.number", "value": 2},
		{"type": "value.number", "value": 3}]}`

	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_any", "list": %s, "values": {{"type": "value.list", "items": [{{"type": "value.number", "value": 4}}, {{"type": "value.number", "value": 2}}]}}}}`,
		list,
	)), true)

	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_any", "list": %s, "values": {{"type": "value.list", "items": [{{"type": "value.number", "value": 4}}, {{"type": "value.number", "value": 5}}]}}}}`,
		list,
	)), false)

	// Empty values: vacuously false.
	testing.expect_value(test, run_toggle(test, fmt.tprintf(
		`{{"type": "list.contains_any", "list": %s, "values": {{"type": "value.list", "items": []}}}}`,
		list,
	)), false)
}

// --- value.in_set ---

@(private = "file")
IN_SET_ROWS := []struct {
	value:    string,
	set:      string,
	expected: bool,
} {
	{`{"type": "value.number", "value": 2}`, `[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 3}]`, true},
	{`{"type": "value.number", "value": 5}`, `[{"type": "value.number", "value": 1}, {"type": "value.number", "value": 2}, {"type": "value.number", "value": 3}]`, false},
	{`{"type": "value.text", "value": "a"}`, `[{"type": "value.text", "value": "a"}, {"type": "value.text", "value": "b"}]`, true},
	{`{"type": "value.text", "value": "z"}`, `[{"type": "value.text", "value": "a"}, {"type": "value.text", "value": "b"}]`, false},
	{`{"type": "value.null"}`, `[{"type": "value.null"}]`, true},
}

@(test)
in_set_tests_deep_equality_membership :: proc(test: ^testing.T) {
	for row in IN_SET_ROWS {
		source := fmt.tprintf(
			`{{"type": "value.in_set", "value": %s, "set": {{"type": "value.list", "items": %s}}}}`,
			row.value,
			row.set,
		)
		testing.expectf(test, run_toggle(test, source) == row.expected, "value.in_set(%s, %s): expected %v", row.value, row.set, row.expected)
	}
}

// --- value.empty / value.not_empty ---

@(private = "file")
EMPTY_ROWS := []struct {
	value:    string,
	expected: bool,
} {
	{`{"type": "value.null"}`, true},
	{`{"type": "value.text", "value": ""}`, true},
	{`{"type": "value.list", "items": []}`, true},
	{`{"type": "value.dictionary", "entries": {}}`, true},
	{`{"type": "value.text", "value": "x"}`, false},
	{`{"type": "value.list", "items": [{"type": "value.number", "value": 1}]}`, false},
	{`{"type": "value.dictionary", "entries": {"a": {"type": "value.number", "value": 1}}}`, false},
	{`{"type": "value.number", "value": 0}`, false},
	{`{"type": "value.number", "value": 1}`, false},
	{`{"type": "value.toggle", "value": false}`, false},
	{`{"type": "value.toggle", "value": true}`, false},
}

@(test)
empty_tests_null_and_the_three_empty_containers :: proc(test: ^testing.T) {
	for row in EMPTY_ROWS {
		source := fmt.tprintf(`{{"type": "value.empty", "value": %s}}`, row.value)
		testing.expectf(test, run_toggle(test, source) == row.expected, "value.empty(%s): expected %v", row.value, row.expected)
	}
}

@(test)
not_empty_is_the_negation_of_empty :: proc(test: ^testing.T) {
	for row in EMPTY_ROWS {
		source := fmt.tprintf(`{{"type": "value.not_empty", "value": %s}}`, row.value)
		testing.expectf(test, run_toggle(test, source) == !row.expected, "value.not_empty(%s): expected %v", row.value, !row.expected)
	}
}
