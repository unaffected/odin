package tests

// value.verify is the opt-in gate on untrusted values: it checks a value
// against an MCP-style schema (type / properties / required / items) and
// either hands the value through unchanged or fails the run with
// .Verification_Failed after appending one finding per mismatch.
//
// Two forms, one meaning. When the authored schema is a literal — its
// whole subtree is value.dictionary / value.list / value.text /
// value.number / value.toggle / value.null — it compiles away into flat
// operand words (node.flags == 0) and the run interprets nothing. When
// the schema is computed (read from context, fetched, built), the node
// keeps a schema node ref (node.flags == 1) and the run interprets the
// dictionary. Both paths produce identical findings for identical
// mismatches; the last test asserts that byte for byte.

import "core:encoding/json"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"
import "../schema"
import task_value "../tasks/value"

// A person schema, authored as literal value.* tasks: an object with a
// required text "name" and a number "age".
@(private = "file")
PERSON_SCHEMA :: `{"type": "value.dictionary", "entries": {
	"type": {"type": "value.text", "value": "object"},
	"properties": {"type": "value.dictionary", "entries": {
		"name": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "string"}}},
		"age": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}}},
	"required": {"type": "value.list", "items": [{"type": "value.text", "value": "name"}]}}}`

// Compiles, encodes, loads and runs source against the given host through
// an explicit Engine, so the findings bag survives for the caller.
// Caller must destroy_run(&running, &program).
@(private = "file")
run_with_host_engine :: proc(
	t: ^testing.T,
	source: string,
	host: engine.Host,
	location := #caller_location,
) -> (
	running: engine.Engine,
	program: engine.Program,
	result: engine.Value,
	error: engine.Run_Error,
) {
	compiled, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(t, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return
	}
	program = compiled

	run_context := engine.make_context()
	running = engine.Engine {
		program     = &program,
		host        = host,
		run_context = new_clone(run_context),
	}
	result, error = engine.run(&running)
	return
}

// A host whose every request answers with the body it was handed.
@(private = "file")
Canned_Response :: struct {
	body: string,
}

@(private = "file")
answer_with_body :: proc(
	user: rawptr,
	method: string,
	url: string,
	headers: map[string]string,
	body: string,
) -> (
	status: int,
	response_headers: map[string]string,
	response_body: string,
	ok: bool,
) {
	canned := (^Canned_Response)(user)
	response_headers = make(map[string]string, allocator = context.temp_allocator)
	response_headers["Content-Type"] = "application/json"
	return 200, response_headers, canned.body, true
}

// The verify node over a host response parsed as JSON.
@(private = "file")
verified_response :: proc(schema_source: string) -> string {
	return strings.concatenate(
		{
			`{"type": "value.verify",
		"value": {"type": "codec.json_parse", "text": {"type": "value.get",
			"value": {"type": "request.get", "url": {"type": "value.text", "value": "https://example.test/person"}},
			"path": {"type": "value.text", "value": "body"}}},
		"schema": `,
			schema_source,
			`}`,
		},
		context.temp_allocator,
	)
}

// number.sum over a verified context read: it typechecks only when the
// static schema refines verify's output to a number.
@(private = "file")
sum_over_verified :: proc(schema_source: string) -> string {
	return strings.concatenate(
		{
			`{"type": "number.sum",
		"left": {"type": "value.verify",
			"value": {"type": "context.get", "key": {"type": "value.text", "value": "amount"}},
			"schema": `,
			schema_source,
			`},
		"right": {"type": "value.number", "value": 1}}`,
		},
		context.temp_allocator,
	)
}

// Both check paths must produce the same findings, in the same order, with
// the same parameters — that is the whole contract between the flat spec
// and the dynamic walk. expected_count guards against a vacuous pass: two
// empty bags are trivially identical.
@(private = "file")
expect_identical_findings :: proc(
	t: ^testing.T,
	static_findings: []engine.Finding,
	dynamic_findings: []engine.Finding,
	expected_count: int,
	location := #caller_location,
) {
	testing.expect_value(t, len(static_findings), expected_count, loc = location)
	testing.expect_value(t, len(dynamic_findings), expected_count, loc = location)
	if len(static_findings) != expected_count || len(dynamic_findings) != expected_count {
		return
	}
	for expected, position in static_findings {
		actual := dynamic_findings[position]
		testing.expect_value(t, actual.path, expected.path, loc = location)
		testing.expect_value(t, actual.rule, expected.rule, loc = location)
		testing.expect_value(t, actual.negated, expected.negated, loc = location)
		testing.expect_value(t, len(actual.parameters), len(expected.parameters), loc = location)
		for name, value in expected.parameters {
			counterpart, present := actual.parameters[name]
			testing.expectf(t, present, "the dynamic path must carry parameter %q", name, loc = location)
			testing.expectf(t, engine.equal_values(counterpart, value), "parameter %q must match", name, loc = location)
		}
	}
}

@(test)
test_verify_passes_value_through :: proc(t: ^testing.T) {
	canned := Canned_Response {
		body = `{"name": "x"}`,
	}
	host := engine.Host {
		user    = &canned,
		request = answer_with_body,
	}
	running, program, result, error := run_with_host_engine(t, verified_response(PERSON_SCHEMA), host)
	defer destroy_run(&running, &program)

	testing.expect_value(t, error, engine.Run_Error.None)
	testing.expect_value(t, len(running.findings), 0)
	person, is_dictionary := result.(map[string]engine.Value)
	testing.expect(t, is_dictionary, "verify must hand the value through unchanged")
	if is_dictionary {
		testing.expect_value(t, person["name"].(string), "x")
	}
}

@(test)
test_verify_mismatch_findings_with_paths :: proc(t: ^testing.T) {
	// The host answers with the wrong shape: no "name" at all, and an "age"
	// that is text instead of a number. Both mismatches are reported, in
	// sorted property order ("age" before "name") — the same order the flat
	// spec stores its properties in, so the finding bag is deterministic.
	canned := Canned_Response {
		body = `{"age": "old"}`,
	}
	host := engine.Host {
		user    = &canned,
		request = answer_with_body,
	}
	running, program, _, error := run_with_host_engine(t, verified_response(PERSON_SCHEMA), host)
	defer destroy_run(&running, &program)

	testing.expect_value(t, error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, len(running.findings), 2)
	if len(running.findings) != 2 {
		return
	}

	testing.expect_value(t, running.findings[0].path, "$.age")
	testing.expect_value(t, running.findings[0].rule, "type")
	testing.expect_value(t, running.findings[0].negated, false)
	testing.expect_value(t, running.findings[0].parameters["expected"].(string), "number")
	testing.expect_value(t, running.findings[0].parameters["actual"].(string), "text")

	testing.expect_value(t, running.findings[1].path, "$.name")
	testing.expect_value(t, running.findings[1].rule, "required")
	testing.expect_value(t, running.findings[1].negated, false)
	testing.expect_value(t, len(running.findings[1].parameters), 0)
}

@(test)
test_verify_static_output_type_refines :: proc(t: ^testing.T) {
	// A static schema is not just a run-time check: it is the task's output
	// type. Downstream of a verified impure call, static typing returns.

	// Structurally, first: the object schema above types as a dictionary
	// with a text "name" and a number "age".
	document, parse_error := json.parse(
		transmute([]byte)verified_response(PERSON_SCHEMA),
		json.DEFAULT_SPECIFICATION,
		false,
		context.temp_allocator,
	)
	testing.expect_value(t, parse_error, json.Error.None)
	report := schema.make_report(context.temp_allocator)
	produced := task_value.validate_value_verify(&report, document.(json.Object), "$")
	testing.expect(t, schema.is_clean(report), "the person schema must author cleanly")
	testing.expect(t, !produced.poisoned, "a static schema must produce a type")
	testing.expect_value(t, produced.type.kind, engine.Type_Kind.Dictionary)
	testing.expect_value(t, len(produced.type.properties), 2)
	name_property, has_name := engine.property_of(produced.type, "name")
	testing.expect(t, has_name, "the refined type must carry \"name\"")
	testing.expect_value(t, name_property.type.kind, engine.Type_Kind.Text)
	age_property, has_age := engine.property_of(produced.type, "age")
	testing.expect(t, has_age, "the refined type must carry \"age\"")
	testing.expect_value(t, age_property.type.kind, engine.Type_Kind.Number)

	// And end to end: number.sum only accepts number-producing children, so
	// this program typechecks exactly when verify refines to a number.
	NUMBER_SCHEMA :: `{"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}`
	TEXT_SCHEMA :: `{"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "string"}}}`

	accepted, accepted_report, accepted_ok := compiler.compile(transmute([]byte)sum_over_verified(NUMBER_SCHEMA))
	testing.expectf(t, accepted_ok, "a number schema must satisfy number.sum: %v", accepted_report.problems)
	compiler.destroy_report(&accepted_report)
	if accepted_ok {
		engine.destroy(&accepted)
	}

	// The negative: change the static schema and the author hears about it.
	rejected, rejected_report, rejected_ok := compiler.compile(transmute([]byte)sum_over_verified(TEXT_SCHEMA))
	defer compiler.destroy_report(&rejected_report)
	testing.expect(t, !rejected_ok, "a text schema must fail number.sum at author time")
	if rejected_ok {
		engine.destroy(&rejected)
		return
	}
	testing.expect_value(t, len(rejected_report.problems), 1)
	if len(rejected_report.problems) == 1 {
		testing.expect_value(t, rejected_report.problems[0].rule, "must_produce")
	}
}

@(test)
test_verify_rejects_a_literal_schema_that_is_not_a_schema :: proc(t: ^testing.T) {
	// A literal schema is read at author time, so a schema that names a type
	// nobody has ("elephant") is an authoring mistake, not a run-time
	// surprise. (The dynamic path cannot know this early; it appends a
	// schema_invalid finding at run time instead.)
	source := `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "elephant"}}}}`
	program, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok, "a literal schema that is not a schema must fail authoring")
	if ok {
		engine.destroy(&program)
		return
	}
	testing.expect_value(t, len(report.problems), 1)
	if len(report.problems) == 1 {
		testing.expect_value(t, report.problems[0].rule, "invalid_verify_schema")
		testing.expect_value(t, report.problems[0].message, `The "schema" field of "value.verify" is not a valid verification schema.`)
	}
}

@(test)
test_verify_static_form_has_no_schema_nodes :: proc(t: ^testing.T) {
	// The whole point of the static form: the schema compiles away. No
	// dictionary and no list node survives — the schema's structure lives
	// in operand words — and none of the schema's own vocabulary
	// ("object", "properties", "required") ever reaches the string table.
	source := `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": ` + PERSON_SCHEMA + `}`
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(t, ok, "compile failed: %v", report.problems)
	compiler.destroy_report(&report)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	root := program.nodes[program.root]
	testing.expect_value(t, root.kind, engine.Kind.Verify)
	testing.expect_value(t, root.flags, u8(0))

	for node in program.nodes {
		testing.expectf(t, node.kind != .Dictionary, "no dictionary node may survive a static schema")
		testing.expectf(t, node.kind != .List, "no list node may survive a static schema")
	}
	for text in program.strings {
		testing.expectf(t, text != "object", "the schema's own vocabulary must not reach the string table")
		testing.expectf(t, text != "properties", "the schema's own vocabulary must not reach the string table")
		testing.expectf(t, text != "required", "the schema's own vocabulary must not reach the string table")
	}
}

@(test)
test_verify_dynamic_schema_from_context :: proc(t: ^testing.T) {
	// The same mismatch, checked two ways over the same value: once against
	// a literal schema flattened into operand words, once against a schema
	// read from the run context at run time. The findings must be identical.
	STATIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": ` + PERSON_SCHEMA + `}`
	DYNAMIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": {"type": "context.get", "key": {"type": "value.text", "value": "person_schema"}}}`

	person := make(map[string]engine.Value, context.temp_allocator)
	person["age"] = "old"

	name_schema := make(map[string]engine.Value, context.temp_allocator)
	name_schema["type"] = "string"
	age_schema := make(map[string]engine.Value, context.temp_allocator)
	age_schema["type"] = "number"
	properties := make(map[string]engine.Value, context.temp_allocator)
	properties["name"] = name_schema
	properties["age"] = age_schema
	required := make([]engine.Value, 1, context.temp_allocator)
	required[0] = "name"
	person_schema := make(map[string]engine.Value, context.temp_allocator)
	person_schema["type"] = "object"
	person_schema["properties"] = properties
	person_schema["required"] = required

	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["person"] = person
	seed["person_schema"] = person_schema

	static_running, static_program, _, static_error := run_with_context(t, STATIC, seed)
	defer destroy_run(&static_running, &static_program)
	testing.expect_value(t, static_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, static_program.nodes[static_program.root].flags, u8(0))

	dynamic_running, dynamic_program, _, dynamic_error := run_with_context(t, DYNAMIC, seed)
	defer destroy_run(&dynamic_running, &dynamic_program)
	testing.expect_value(t, dynamic_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, dynamic_program.nodes[dynamic_program.root].flags, u8(1))

	// Two findings, not zero: the identical-bags claim must not pass vacuously.
	expect_identical_findings(t, static_running.findings[:], dynamic_running.findings[:], 2)

	// A dynamic schema that is not a schema is the one failure only this
	// path can have: it says so at the verify path and fails the run.
	broken_seed := make(map[string]engine.Value, context.temp_allocator)
	broken_seed["person"] = person
	broken_seed["person_schema"] = "an object, I promise"
	broken_running, broken_program, _, broken_error := run_with_context(t, DYNAMIC, broken_seed)
	defer destroy_run(&broken_running, &broken_program)
	testing.expect_value(t, broken_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, len(broken_running.findings), 1)
	if len(broken_running.findings) == 1 {
		testing.expect_value(t, broken_running.findings[0].path, "$")
		testing.expect_value(t, broken_running.findings[0].rule, "schema_invalid")
	}
}

// An order: an object whose "items" is an array of objects, each requiring a
// number "quantity". Nested cursor arithmetic (a list's item spec, walked
// once per element) and the "$.items.N.field" path grammar in one schema.
@(private = "file")
ORDER_SCHEMA :: `{"type": "value.dictionary", "entries": {
	"type": {"type": "value.text", "value": "object"},
	"properties": {"type": "value.dictionary", "entries": {
		"items": {"type": "value.dictionary", "entries": {
			"type": {"type": "value.text", "value": "array"},
			"items": {"type": "value.dictionary", "entries": {
				"type": {"type": "value.text", "value": "object"},
				"properties": {"type": "value.dictionary", "entries": {
					"quantity": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}}},
				"required": {"type": "value.list", "items": [{"type": "value.text", "value": "quantity"}]}}}}}}},
	"required": {"type": "value.list", "items": [{"type": "value.text", "value": "items"}]}}}`

// The same order schema as a run-time value, for the dynamic path.
@(private = "file")
order_schema_value :: proc() -> engine.Value {
	number_schema := make(map[string]engine.Value, context.temp_allocator)
	number_schema["type"] = "number"
	line_properties := make(map[string]engine.Value, context.temp_allocator)
	line_properties["quantity"] = number_schema
	line_required := make([]engine.Value, 1, context.temp_allocator)
	line_required[0] = "quantity"
	line_schema := make(map[string]engine.Value, context.temp_allocator)
	line_schema["type"] = "object"
	line_schema["properties"] = line_properties
	line_schema["required"] = line_required

	items_schema := make(map[string]engine.Value, context.temp_allocator)
	items_schema["type"] = "array"
	items_schema["items"] = line_schema
	order_properties := make(map[string]engine.Value, context.temp_allocator)
	order_properties["items"] = items_schema
	order_required := make([]engine.Value, 1, context.temp_allocator)
	order_required[0] = "items"
	order_schema := make(map[string]engine.Value, context.temp_allocator)
	order_schema["type"] = "object"
	order_schema["properties"] = order_properties
	order_schema["required"] = order_required
	return order_schema
}

@(test)
test_verify_checks_list_items_on_both_paths :: proc(t: ^testing.T) {
	// Three order lines: the first is fine, the second's quantity is text,
	// the third has no quantity at all. Every element is checked against the
	// one item spec, and the findings name the element by index.
	STATIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "order"}},
		"schema": ` + ORDER_SCHEMA + `}`
	DYNAMIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "order"}},
		"schema": {"type": "context.get", "key": {"type": "value.text", "value": "order_schema"}}}`

	good_line := make(map[string]engine.Value, context.temp_allocator)
	good_line["quantity"] = f64(1)
	text_line := make(map[string]engine.Value, context.temp_allocator)
	text_line["quantity"] = "two"
	empty_line := make(map[string]engine.Value, context.temp_allocator)
	lines := make([]engine.Value, 3, context.temp_allocator)
	lines[0] = good_line
	lines[1] = text_line
	lines[2] = empty_line
	order := make(map[string]engine.Value, context.temp_allocator)
	order["items"] = lines

	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["order"] = order
	seed["order_schema"] = order_schema_value()

	static_running, static_program, _, static_error := run_with_context(t, STATIC, seed)
	defer destroy_run(&static_running, &static_program)
	testing.expect_value(t, static_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, static_program.nodes[static_program.root].flags, u8(0))
	testing.expect_value(t, len(static_running.findings), 2)
	if len(static_running.findings) == 2 {
		testing.expect_value(t, static_running.findings[0].path, "$.items.1.quantity")
		testing.expect_value(t, static_running.findings[0].rule, "type")
		testing.expect_value(t, static_running.findings[0].parameters["expected"].(string), "number")
		testing.expect_value(t, static_running.findings[0].parameters["actual"].(string), "text")
		testing.expect_value(t, static_running.findings[1].path, "$.items.2.quantity")
		testing.expect_value(t, static_running.findings[1].rule, "required")
	}

	dynamic_running, dynamic_program, _, dynamic_error := run_with_context(t, DYNAMIC, seed)
	defer destroy_run(&dynamic_running, &dynamic_program)
	testing.expect_value(t, dynamic_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, dynamic_program.nodes[dynamic_program.root].flags, u8(1))

	expect_identical_findings(t, static_running.findings[:], dynamic_running.findings[:], 2)
}

@(test)
test_verify_rejects_required_naming_an_undeclared_property :: proc(t: ^testing.T) {
	// A schema that requires what it never describes is a broken schema, not
	// a gate that happens to pass: without this, {"type": "object",
	// "required": ["name"]} would verify every object alive. Both paths say
	// so — the static one at author time, the dynamic one at run time.
	BROKEN_SCHEMA :: `{"type": "value.dictionary", "entries": {
		"type": {"type": "value.text", "value": "object"},
		"required": {"type": "value.list", "items": [{"type": "value.text", "value": "name"}]}}}`
	STATIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": ` + BROKEN_SCHEMA + `}`
	DYNAMIC :: `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": {"type": "context.get", "key": {"type": "value.text", "value": "person_schema"}}}`

	static_source: string = STATIC
	program, report, ok := compiler.compile(transmute([]byte)static_source)
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok, "a required name with no property spec must fail authoring")
	if ok {
		engine.destroy(&program)
	} else {
		testing.expect_value(t, len(report.problems), 1)
		if len(report.problems) == 1 {
			testing.expect_value(t, report.problems[0].rule, "invalid_verify_schema")
		}
	}

	// The dynamic path cannot see it until the schema arrives, so it fails
	// the run with schema_invalid at the verify path — never a silent pass.
	person := make(map[string]engine.Value, context.temp_allocator)
	required := make([]engine.Value, 1, context.temp_allocator)
	required[0] = "name"
	person_schema := make(map[string]engine.Value, context.temp_allocator)
	person_schema["type"] = "object"
	person_schema["required"] = required
	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["person"] = person
	seed["person_schema"] = person_schema

	running, dynamic_program, _, error := run_with_context(t, DYNAMIC, seed)
	defer destroy_run(&running, &dynamic_program)
	testing.expect_value(t, error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, len(running.findings), 1)
	if len(running.findings) == 1 {
		testing.expect_value(t, running.findings[0].path, "$")
		testing.expect_value(t, running.findings[0].rule, "schema_invalid")
	}
}
