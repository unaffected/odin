package tests

// Round verification: the end-to-end assertions the feature plan
// (docs/superpowers/plans/2026-08-08-tasks-verification-validation-platform.md,
// "Round verification") makes about the whole tasks/verification/validation
// round, rather than about any one task. Five tests, one per bullet:
//
//   1. one validation program over one record — pure rules, a checksum
//      validator, a conditional rule, indexed list.each element rules and a
//      batched service rule — asserting the exact finding bag, its order,
//      bail-per-field, and the rendered sentences through every layer of
//      the messages resolution order.
//   2. value.verify against a host answering the wrong shape, compiled with
//      provenance: the blamed node names the authored task and path.
//   3. an aliased catalog program encodes byte-identical to its
//      hand-written primitive equivalent.
//   4. serving binaries carry no message templates and no provenance
//      paths, and are byte-identical with and without the provenance side
//      artifact.
//   5. a static-schema verify program interprets nothing at run time, and a
//      compiled validation program carries no rule prose.

import "core:slice"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"
import "../messages"
import "../schema"

// --- 1. the end-to-end validation program -----------------------------

// One program, one record, five document fields, in document order:
//
//   name      two pure rules (required, then min_length) under
//             validate.field — bail-per-field means an empty name reports
//             "required" only.
//   document  the text.cpf checksum validator (shape + two mod-11 digits).
//   company   a conditional rule: required only when is_business is true,
//             composed out of flow.conditional, no required_if task.
//   items     list.each element rules with run-time indexed paths
//             ("items.<index>.quantity"), built from text.replace over
//             codec.json_print of $callback.index.
//   users     one batched validate.service node: two checks, one host call.
@(private = "file")
RECORD_SOURCE :: `{
	"type": "validate.record",
	"fields": [
		{"type": "validate.field", "checks": [
			{"type": "validate.rule",
				"check": {"type": "guard.greater",
					"left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "name"}}},
					"right": {"type": "value.number", "value": 0}},
				"path": {"type": "value.text", "value": "name"},
				"rule": "required"},
			{"type": "validate.rule",
				"check": {"type": "guard.greater_or_equal",
					"left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "name"}}},
					"right": {"type": "value.number", "value": 3}},
				"path": {"type": "value.text", "value": "name"},
				"rule": "min_length",
				"parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 3}}}}
		]},
		{"type": "validate.field", "checks": [
			{"type": "validate.rule",
				"check": {"type": "text.cpf", "value": {"type": "context.get", "key": {"type": "value.text", "value": "document"}}},
				"path": {"type": "value.text", "value": "document"},
				"rule": "cpf"}
		]},
		{"type": "validate.field", "checks": [
			{"type": "flow.conditional",
				"condition": {"type": "guard.equal",
					"left": {"type": "context.get", "key": {"type": "value.text", "value": "is_business"}},
					"right": {"type": "value.toggle", "value": true}},
				"on_pass": {"type": "validate.rule",
					"check": {"type": "guard.greater",
						"left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "company"}}},
						"right": {"type": "value.number", "value": 0}},
					"path": {"type": "value.text", "value": "company"},
					"rule": "required_if",
					"parameters": {"type": "value.dictionary", "entries": {"other": {"type": "value.text", "value": "is_business"}}}},
				"on_fail": {"type": "value.toggle", "value": true}}
		]},
		{"type": "validate.field", "checks": [
			{"type": "list.each",
				"list": {"type": "context.get", "key": {"type": "value.text", "value": "items"}},
				"callback": {"type": "validate.rule",
					"check": {"type": "guard.greater_or_equal",
						"left": {"type": "value.get",
							"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}},
							"path": {"type": "value.text", "value": "quantity"}},
						"right": {"type": "value.number", "value": 1}},
					"path": {"type": "text.replace",
						"text": {"type": "value.text", "value": "items.INDEX.quantity"},
						"match": {"type": "value.text", "value": "INDEX"},
						"replacement": {"type": "codec.json_print",
							"value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.index"}}}},
					"rule": "min",
					"parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 1}}}}}
		]},
		{"type": "validate.service",
			"resource": "users",
			"checks": [
				{"type": "value.dictionary", "entries": {
					"rule": {"type": "value.text", "value": "unique"},
					"field": {"type": "value.text", "value": "email"},
					"path": {"type": "value.text", "value": "email"},
					"value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}}},
				{"type": "value.dictionary", "entries": {
					"rule": {"type": "value.text", "value": "exists"},
					"field": {"type": "value.text", "value": "team_id"},
					"path": {"type": "value.text", "value": "team_id"},
					"value": {"type": "context.get", "key": {"type": "value.text", "value": "team_id"}}}}
			]}
	]
}`

@(private = "file")
Round_Service_Recording :: struct {
	calls:      int,
	checks_len: int,
	resource:   string,
}

// The taken email fails; every other check passes — all in one call.
@(private = "file")
round_service :: proc(user: rawptr, resource: string, checks: []engine.Service_Check) -> (passed: []bool, ok: bool) {
	recording := (^Round_Service_Recording)(user)
	recording.calls += 1
	recording.checks_len = len(checks)
	recording.resource = resource

	answers := make([]bool, len(checks), context.temp_allocator)
	for check, position in checks {
		answers[position] = check.rule != "unique"
	}
	return answers, true
}

@(private = "file")
line_item :: proc(quantity: f64) -> engine.Value {
	line := make(map[string]engine.Value, context.temp_allocator)
	line["quantity"] = quantity
	return line
}

@(test)
test_round_end_to_end_validation_program :: proc(t: ^testing.T) {
	recording: Round_Service_Recording
	host := engine.Host {
		user    = &recording,
		service = round_service,
	}

	compiled, report, compiled_ok := compiler.compile(transmute([]byte)string(RECORD_SOURCE))
	testing.expectf(t, compiled_ok, "compile failed: %v", report.problems)
	compiler.destroy_report(&report)
	if !compiled_ok {
		return
	}
	program := compiled

	// The record under validation: an empty name (two broken rules, one
	// finding), a CPF whose check digits are wrong (the valid form of these
	// nine digits ends "-09"), a business with no company name, two line
	// items of which the second has no quantity, and an email already taken.
	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["name"] = ""
	seed["document"] = "123.456.789-00"
	seed["is_business"] = true
	seed["company"] = ""
	seed["items"] = []engine.Value{line_item(5), line_item(0)}
	seed["email"] = "taken@example.com"
	seed["team_id"] = f64(7)

	run_context := engine.make_context()
	for key, value in seed {
		engine.store(&run_context, key, value)
	}
	running := engine.Engine {
		program     = &program,
		host        = host,
		run_context = new_clone(run_context),
	}
	result, run_error := engine.run(&running)
	defer destroy_run(&running, &program)

	testing.expect_value(t, run_error, engine.Run_Error.None)
	testing.expect_value(t, result.(bool), false)

	// One host round trip for the whole resource, both checks in it.
	testing.expect_value(t, recording.calls, 1)
	testing.expect_value(t, recording.checks_len, 2)
	testing.expect_value(t, recording.resource, "users")

	// The exact bag: five findings, in document order, each with its rule
	// and its parameters. Field four's path was built at run time from the
	// element index; the name field contributed exactly one finding even
	// though both of its rules would have failed (bail-per-field).
	Expected :: struct {
		path: string,
		rule: string,
	}
	expected := []Expected {
		{"name", "required"},
		{"document", "cpf"},
		{"company", "required_if"},
		{"items.1.quantity", "min"},
		{"email", "unique"},
	}
	testing.expect_value(t, len(running.findings), len(expected))
	if len(running.findings) != len(expected) {
		for finding in running.findings {
			testing.expectf(t, false, "unexpected finding: %v %v", finding.path, finding.rule)
		}
		return
	}
	for want, position in expected {
		testing.expect_value(t, running.findings[position].path, want.path)
		testing.expect_value(t, running.findings[position].rule, want.rule)
		testing.expect_value(t, running.findings[position].negated, false)
	}

	// Parameters travel with the finding, locale-free, ready for rendering.
	testing.expect_value(t, len(running.findings[0].parameters), 0)
	testing.expect_value(t, running.findings[2].parameters["other"].(string), "is_business")
	testing.expect_value(t, running.findings[3].parameters["min"].(f64), 1)

	// No min_length finding anywhere: the name field bailed.
	for finding in running.findings {
		testing.expectf(t, finding.rule != "min_length", "bail-per-field must suppress the second rule on \"name\"")
	}

	// Rendering: four findings, four different layers of the resolution
	// order, one Options.
	labels := make(map[string]string, context.temp_allocator)
	labels["name"] = "full name"
	labels["document"] = "CPF"
	labels["email"] = "email address"

	field_overrides := make(map[string]messages.Template, context.temp_allocator)
	field_overrides["name/required"] = {message = "Please tell us your {field}."}

	application_overrides := make(map[string]messages.Template, context.temp_allocator)
	application_overrides["required_if"] = {message = "The {field} is required when {other} is set."}

	catalog_templates := make(map[string]messages.Template, context.temp_allocator)
	catalog_templates["cpf"] = {message = "O {field} deve ser um CPF valido."}
	catalogs := make([dynamic]messages.Catalog, context.temp_allocator)
	append(&catalogs, messages.Catalog{locale = "pt-BR", templates = catalog_templates})

	options := messages.Options {
		locale                = "pt-BR",
		labels                = labels,
		field_overrides       = field_overrides,
		application_overrides = application_overrides,
		catalogs              = catalogs[:],
	}

	// 1. field override
	testing.expect_value(t, messages.render(running.findings[0], options, context.temp_allocator), "Please tell us your full name.")
	// 3. locale catalog
	testing.expect_value(t, messages.render(running.findings[1], options, context.temp_allocator), "O CPF deve ser um CPF valido.")
	// 2. application override
	testing.expect_value(t, messages.render(running.findings[2], options, context.temp_allocator), "The company is required when is_business is set.")
	// 4. rule default (messages/catalog.odin's "unique")
	testing.expect_value(t, messages.render(running.findings[4], options, context.temp_allocator), "The email address must be unique.")
	// The same layer for a bound rule, interpolating the bound the finding
	// carried: "min" has its own rule default, so this no longer falls
	// through to the hardcoded "is invalid" sentence. The field has no
	// label here, so the path is the field name.
	testing.expect_value(t, messages.render(running.findings[3], options, context.temp_allocator), "The items.1.quantity must be at least 1.")
}

// --- 2. verify end to end, with authored-path provenance ---------------

@(private = "file")
ROUND_PERSON_SCHEMA :: `{"type": "value.dictionary", "entries": {
	"type": {"type": "value.text", "value": "object"},
	"properties": {"type": "value.dictionary", "entries": {
		"name": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "string"}}},
		"age": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}}},
	"required": {"type": "value.list", "items": [{"type": "value.text", "value": "name"}]}}}`

// The verify node is authored one level down, at "$.value", so the blamed
// path proves provenance carries the real authored path and not just "$".
@(private = "file")
VERIFIED_FETCH :: `{"type": "value.get",
	"value": {"type": "value.verify",
		"value": {"type": "codec.json_parse", "text": {"type": "value.get",
			"value": {"type": "request.get", "url": {"type": "value.text", "value": "https://example.test/person"}},
			"path": {"type": "value.text", "value": "body"}}},
		"schema": ` + ROUND_PERSON_SCHEMA + `},
	"path": {"type": "value.text", "value": "name"}}`

@(private = "file")
Round_Response :: struct {
	body: string,
}

@(private = "file")
round_answer :: proc(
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
	canned := (^Round_Response)(user)
	response_headers = make(map[string]string, allocator = context.temp_allocator)
	response_headers["Content-Type"] = "application/json"
	return 200, response_headers, canned.body, true
}

@(test)
test_round_verify_mock_host_wrong_shape :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}

	program, report, compiled_ok := compiler.compile(transmute([]byte)string(VERIFIED_FETCH), context.allocator, &provenance)
	testing.expectf(t, compiled_ok, "compile failed: %v", report.problems)
	compiler.destroy_report(&report)
	if !compiled_ok {
		return
	}
	testing.expect_value(t, len(provenance), len(program.nodes))

	// The host answers the wrong shape: no "name", and an "age" that is text.
	canned := Round_Response {
		body = `{"age": "old"}`,
	}
	host := engine.Host {
		user    = &canned,
		request = round_answer,
	}
	run_context := engine.make_context()
	running := engine.Engine {
		program     = &program,
		host        = host,
		run_context = new_clone(run_context),
	}
	_, run_error := engine.run(&running)
	defer destroy_run(&running, &program)

	testing.expect_value(t, run_error, engine.Run_Error.Verification_Failed)
	testing.expect_value(t, len(running.findings), 2)
	if len(running.findings) == 2 {
		testing.expect_value(t, running.findings[0].path, "$.age")
		testing.expect_value(t, running.findings[0].rule, "type")
		testing.expect_value(t, running.findings[1].path, "$.name")
		testing.expect_value(t, running.findings[1].rule, "required")
	}

	// And the failure is attributed to the task the author actually wrote,
	// at the path they wrote it at.
	testing.expect(t, running.failed_node != engine.NO_FAILED_NODE)
	blamed := provenance[running.failed_node]
	testing.expect_value(t, blamed.task, "value.verify")
	testing.expect_value(t, blamed.path, "$.value")
}

// --- 3. aliases erase completely --------------------------------------

@(private = "file")
EMAIL_PATTERN :: `^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}$`

// Three aliases at once — value.is_type with a bound kind, text.matches
// with a bound pattern, number.multiple_of with a bound divisor — under one
// logic.all. The serving bytes are the primitive program's, exactly.
@(test)
test_round_alias_catalog_binary_size :: proc(t: ^testing.T) {
	aliased, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "logic.all",
		"conditions": [
			{"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}},
			{"type": "text.email", "value": {"type": "context.get", "key": {"type": "value.text", "value": "e"}}},
			{"type": "number.even", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}}
		]}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&aliased)

	primitive, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "logic.all",
		"conditions": [
			{"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}},
			{"type": "text.matches", "value": {"type": "context.get", "key": {"type": "value.text", "value": "e"}}, "pattern": "` + EMAIL_PATTERN + `"},
			{"type": "number.multiple_of", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}, "divisor": {"type": "value.number", "value": 2}}
		]}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&primitive)

	testing.expectf(t, ok_a, "the aliased program must compile: %v", report_a.problems)
	testing.expectf(t, ok_b, "the primitive program must compile: %v", report_b.problems)
	if !ok_a || !ok_b {
		return
	}
	testing.expect_value(t, len(aliased.bytes), len(primitive.bytes))
	testing.expect(t, slice.equal(aliased.bytes, primitive.bytes), "an aliased catalog program must encode byte-identical to its primitive equivalent")
}

// --- 4. serving-binary hygiene ----------------------------------------

// A catalog-using validation program: aliases, a composite validator, a
// rule bridge — everything the authoring layer offers, none of which may
// leave a trace in the bytes the app ships.
@(private = "file")
CATALOG_EXEMPLAR :: `{
	"type": "validate.record",
	"fields": [
		{"type": "validate.field", "checks": [
			{"type": "validate.rule",
				"check": {"type": "text.email", "value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}},
				"path": {"type": "value.text", "value": "email"},
				"rule": "email"}
		]},
		{"type": "validate.field", "checks": [
			{"type": "validate.rule",
				"check": {"type": "text.cpf", "value": {"type": "context.get", "key": {"type": "value.text", "value": "document"}}},
				"path": {"type": "value.text", "value": "document"},
				"rule": "cpf"}
		]}
	]}`

@(test)
test_round_serving_binary_carries_no_provenance_or_templates :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}

	with, report_a, ok_a := compiler.compile(transmute([]byte)string(CATALOG_EXEMPLAR), context.allocator, &provenance)
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&with)
	without, report_b, ok_b := compiler.compile(transmute([]byte)string(CATALOG_EXEMPLAR))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&without)
	testing.expectf(t, ok_a && ok_b, "the exemplar must compile: %v", report_a.problems)
	if !ok_a || !ok_b {
		return
	}

	// The authoring build produced provenance for every node...
	testing.expect_value(t, len(provenance), len(with.nodes))
	// ...and cost the serving binary nothing: same bytes either way.
	testing.expect(t, slice.equal(with.bytes, without.bytes), "provenance must be a side artifact, never bytes in the program")

	// No message template and no authored path ever reaches the bytes: the
	// renderer's prose lives in the messages package, the paths in the side
	// artifact. Findings carry rule ids and value paths, which is all the
	// program needs to say.
	serving := string(with.bytes)
	testing.expect(t, !strings.contains(serving, "{field}"), "no message template may reach the serving binary")
	testing.expect(t, !strings.contains(serving, "The "), "no rendered prose may reach the serving binary")
	testing.expect(t, !strings.contains(serving, "$."), "no authored provenance path may reach the serving binary")
	// Regex patterns legitimately contain braces ("[0-9]{3}"), so the string
	// table is checked for the placeholders themselves, not for '{'.
	for text in with.strings {
		testing.expectf(t, !strings.contains(text, "{field}"), "no template placeholder may reach the string table: %q", text)
		testing.expectf(t, !strings.contains(text, "{rule}"), "no template placeholder may reach the string table: %q", text)
		testing.expectf(t, !strings.contains(text, "must be"), "no message prose may reach the string table: %q", text)
	}
}

// --- 5. zero interpretation, at round level ---------------------------

@(test)
test_round_static_verify_zero_interpretation :: proc(t: ^testing.T) {
	// A static schema is compiled away into operand words: the verify node
	// has no schema node ref (flags == 0), no dictionary or list node
	// survives to be walked, and none of the schema's own vocabulary is in
	// the string table to be compared against at run time.
	static_source := `{"type": "value.verify",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "person"}},
		"schema": ` + ROUND_PERSON_SCHEMA + `}`
	verify_program, verify_report, verify_ok := compiler.compile(transmute([]byte)static_source)
	testing.expectf(t, verify_ok, "compile failed: %v", verify_report.problems)
	compiler.destroy_report(&verify_report)
	if !verify_ok {
		return
	}
	defer engine.destroy(&verify_program)

	root := verify_program.nodes[verify_program.root]
	testing.expect_value(t, root.kind, engine.Kind.Verify)
	testing.expect_value(t, root.flags, u8(0))
	for node in verify_program.nodes {
		testing.expectf(t, node.kind != .Dictionary, "no dictionary node may survive a static schema")
		testing.expectf(t, node.kind != .List, "no list node may survive a static schema")
	}
	for text in verify_program.strings {
		testing.expectf(t, text != "object", "the schema's own vocabulary must not reach the string table")
		testing.expectf(t, text != "properties", "the schema's own vocabulary must not reach the string table")
		testing.expectf(t, text != "required", "the schema's own vocabulary must not reach the string table")
	}

	// The same claim for validation: a compiled rule carries operand words
	// only — a check node, a path node, a rule-id string, a negation bit and
	// (optionally) a parameters node. No rule metadata, no prose, nothing to
	// interpret beyond resolving the operands the run already resolves.
	rules_program, rules_report, rules_ok := compiler.compile(transmute([]byte)string(CATALOG_EXEMPLAR))
	testing.expectf(t, rules_ok, "compile failed: %v", rules_report.problems)
	compiler.destroy_report(&rules_report)
	if !rules_ok {
		return
	}
	defer engine.destroy(&rules_program)

	rule_nodes := 0
	for node in rules_program.nodes {
		if node.kind != .Rule {
			continue
		}
		rule_nodes += 1
		testing.expect(t, node.count == 4 || node.count == 5, "a rule node is check, path, rule id, negation, and at most parameters")
	}
	testing.expect_value(t, rule_nodes, 2)
}
