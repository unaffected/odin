package tests

import "core:testing"
import "../compiler"
import "../engine"

@(test)
test_report_problems_carry_rule_and_parameters :: proc(t: ^testing.T) {
	_, report, ok := compiler.compile(transmute([]byte)string(`{"type": "no.such_task"}`))
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok)
	testing.expect_value(t, len(report.problems), 1)
	testing.expect_value(t, report.problems[0].rule, "unknown_task")
	testing.expect_value(t, report.problems[0].parameters["task"], "no.such_task")
}

@(test)
test_engine_finding_bag_clones_and_resets :: proc(t: ^testing.T) {
	running := engine.Engine{}
	parameters := make(map[string]engine.Value, context.temp_allocator)
	parameters["min"] = engine.Value(f64(1))
	engine.append_finding(&running, "items.2.quantity", "min", false, parameters)
	testing.expect_value(t, len(running.findings), 1)
	testing.expect_value(t, running.findings[0].path, "items.2.quantity")
	testing.expect_value(t, running.findings[0].parameters["min"].(f64), 1)
	// append_finding only clones — parameters is still ours, still holds
	// "min", proving the call didn't take ownership of it.
	testing.expect_value(t, parameters["min"].(f64), 1)
	engine.destroy_findings(&running)
	testing.expect_value(t, len(running.findings), 0)
}

@(test)
test_run_program_frees_the_findings_it_produced :: proc(t: ^testing.T) {
	// run_program owns its Engine and destroys everything that Engine
	// allocated, the findings bag included. Before that was true, every
	// fire-and-forget run over a program that appends findings leaked one
	// path, one rule id, and one parameter map per finding — a leak the
	// suite's memory tracking reports against this test.
	//
	// The consequence is documented on run_program and asserted here: the
	// bag is gone by the time it returns, so a caller who needs findings
	// must run its own Engine through run_engine instead.
	source := `{
		"type": "validate.rule",
		"check": {"type": "value.toggle", "value": false},
		"path": {"type": "value.text", "value": "email"},
		"rule": "email"}`
	program, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
	testing.expectf(t, ok, "compile failed: %v", report.problems)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	result, run_error := engine.run_program(&program, engine.default_host())
	testing.expect_value(t, run_error, engine.Run_Error.None)
	testing.expect_value(t, result.(bool), false)
}
