package tests

// validate.rule is the bridge from a predicate to a finding: it wraps a
// toggle-producing check, and when the check disagrees with what was
// expected (accounting for negation), it appends a structured Finding to
// the engine's bag instead of failing the run. validate.field groups a
// document field's rules with bail-per-field semantics (first failure
// suppresses the rest); validate.record collects across fields without
// bailing.

import "core:testing"

import "../compiler"
import "../engine"

// Compiles source, encodes/loads it, seeds a fresh run context with seed,
// and runs it through an explicit Engine so the findings bag (and the
// context) survive the call for the caller to inspect. Caller must
// destroy(running) — see below.
run_with_context :: proc(t: ^testing.T, source: string, seed: map[string]engine.Value, location := #caller_location) -> (running: engine.Engine, program: engine.Program, result: engine.Value, error: engine.Run_Error) {
	report: compiler.Report
	compiled, compile_report, ok := compiler.compile(transmute([]byte)source)
	report = compile_report
	testing.expectf(t, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return
	}
	program = compiled

	run_context := engine.make_context()
	for key, value in seed {
		engine.store(&run_context, key, value)
	}

	running = engine.Engine {
		program     = &program,
		host        = engine.default_host(),
		run_context = new_clone(run_context),
	}
	result, error = engine.run(&running)
	return
}

// destroy_run releases everything run_with_context allocated: the
// findings bag, the frame stack, the run context, and the program.
destroy_run :: proc(running: ^engine.Engine, program: ^engine.Program) {
	engine.destroy_findings(running)
	delete(running.frames)
	engine.destroy_context(running.run_context)
	free(running.run_context)
	engine.destroy(program)
}

@(test)
test_rule_appends_finding_on_failure :: proc(t: ^testing.T) {
	source := `{
		"type": "validate.rule",
		"check": {"type": "guard.greater", "left": {"type": "context.get", "key": {"type": "value.text", "value": "age"}}, "right": {"type": "value.number", "value": 17}},
		"path": {"type": "value.text", "value": "age"},
		"rule": "min",
		"parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 18}}}
	}`

	// age = 10: not > 17, so the check fails and the rule appends a finding.
	failing_seed := make(map[string]engine.Value, context.temp_allocator)
	failing_seed["age"] = f64(10)
	failing_running, failing_program, failing_result, failing_error := run_with_context(t, source, failing_seed)
	defer destroy_run(&failing_running, &failing_program)
	testing.expect_value(t, failing_error, engine.Run_Error.None)
	testing.expect_value(t, failing_result.(bool), false)
	testing.expect_value(t, len(failing_running.findings), 1)
	testing.expect_value(t, failing_running.findings[0].path, "age")
	testing.expect_value(t, failing_running.findings[0].rule, "min")
	testing.expect_value(t, failing_running.findings[0].negated, false)
	testing.expect_value(t, failing_running.findings[0].parameters["min"].(f64), 18)

	// age = 30: 30 > 17, the check passes, no finding.
	passing_seed := make(map[string]engine.Value, context.temp_allocator)
	passing_seed["age"] = f64(30)
	passing_running, passing_program, passing_result, passing_error := run_with_context(t, source, passing_seed)
	defer destroy_run(&passing_running, &passing_program)
	testing.expect_value(t, passing_error, engine.Run_Error.None)
	testing.expect_value(t, passing_result.(bool), true)
	testing.expect_value(t, len(passing_running.findings), 0)
}

@(test)
test_field_bails_after_first_failure :: proc(t: ^testing.T) {
	// Two rules over "name": a "required" style rule (fails when name is
	// empty text) and a "min_length" style rule (fails when name is
	// shorter than 3 characters). With name = "" both rules would fail in
	// isolation, but bail-per-field must stop after the first: exactly one
	// finding, and the second check never even runs (it would append a
	// second finding for the same field if it ran).
	source := `{
		"type": "validate.field",
		"checks": [
			{
				"type": "validate.rule",
				"check": {"type": "guard.greater", "left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "name"}}}, "right": {"type": "value.number", "value": 0}},
				"path": {"type": "value.text", "value": "name"},
				"rule": "required"
			},
			{
				"type": "validate.rule",
				"check": {"type": "guard.greater_or_equal", "left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "name"}}}, "right": {"type": "value.number", "value": 3}},
				"path": {"type": "value.text", "value": "name"},
				"rule": "min_length"
			}
		]
	}`

	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["name"] = ""
	running, program, result, error := run_with_context(t, source, seed)
	defer destroy_run(&running, &program)
	testing.expect_value(t, error, engine.Run_Error.None)
	testing.expect_value(t, result.(bool), false)
	testing.expect_value(t, len(running.findings), 1)
	testing.expect_value(t, running.findings[0].rule, "required")
}

@(test)
test_record_collects_across_fields_in_document_order :: proc(t: ^testing.T) {
	// Two validate.fields, each with a single failing rule. validate.record
	// must not bail between fields: both findings show up, in the document
	// order the fields were authored.
	source := `{
		"type": "validate.record",
		"fields": [
			{
				"type": "validate.field",
				"checks": [
					{
						"type": "validate.rule",
						"check": {"type": "guard.greater", "left": {"type": "context.get", "key": {"type": "value.text", "value": "age"}}, "right": {"type": "value.number", "value": 17}},
						"path": {"type": "value.text", "value": "age"},
						"rule": "min"
					}
				]
			},
			{
				"type": "validate.field",
				"checks": [
					{
						"type": "validate.rule",
						"check": {"type": "guard.greater_or_equal", "left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "name"}}}, "right": {"type": "value.number", "value": 3}},
						"path": {"type": "value.text", "value": "name"},
						"rule": "min_length"
					}
				]
			}
		]
	}`

	seed := make(map[string]engine.Value, context.temp_allocator)
	seed["age"] = f64(10)
	seed["name"] = "ab"
	running, program, result, error := run_with_context(t, source, seed)
	defer destroy_run(&running, &program)
	testing.expect_value(t, error, engine.Run_Error.None)
	testing.expect_value(t, result.(bool), false)
	testing.expect_value(t, len(running.findings), 2)
	testing.expect_value(t, running.findings[0].path, "age")
	testing.expect_value(t, running.findings[0].rule, "min")
	testing.expect_value(t, running.findings[1].path, "name")
	testing.expect_value(t, running.findings[1].rule, "min_length")
}
