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
