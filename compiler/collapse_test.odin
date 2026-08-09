package compiler

// The collapse pass: pure branches fold into literals, impure nodes and
// their ancestors survive, static conditionals pick their branch, dead
// nodes vanish, and deterministic failures become compile problems.

import "core:strings"
import "core:testing"

import "../machine"

@(private = "file")
compile_program :: proc(test: ^testing.T, source: string, location := #caller_location) -> (program: machine.Program, ok: bool) {
	compiled, report, compiled_ok := compile(transmute([]byte)source)
	testing.expectf(test, compiled_ok, "compile failed: %v", report.problems, loc = location)
	destroy_report(&report)
	return compiled, compiled_ok
}

@(test)
collapse_folds_pure_arithmetic_to_one_literal :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "sum",
		"left": {"type": "product",
			"left": {"type": "number", "value": 3},
			"right": {"type": "number", "value": 4}},
		"right": {"type": "number", "value": 5}}`)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, machine.Kind.Number)
	testing.expect_value(test, program.nodes[program.root].value, 17)
}

@(test)
collapse_keeps_impure_nodes_and_folds_their_operands :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "product",
		"left": {"type": "random",
			"min": {"type": "number", "value": 1},
			"max": {"type": "sum",
				"left": {"type": "number", "value": 10},
				"right": {"type": "number", "value": 10}}},
		"right": {"type": "number", "value": 2}}`)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	// random survives with its two literal bounds (the max folded from
	// 10+10 to 20); the product and its literal 2 survive because one
	// operand is impure. Five nodes total.
	testing.expect_value(test, len(program.nodes), 5)
	testing.expect_value(test, program.nodes[program.root].kind, machine.Kind.Product)
	found_folded_maximum := false
	for node in program.nodes {
		if node.kind == .Number && node.value == 20 {
			found_folded_maximum = true
		}
		testing.expect(test, node.kind != .Sum, "the pure sum must have folded away")
	}
	testing.expect(test, found_folded_maximum, "random's maximum must fold to 20")
}

@(test)
collapse_picks_static_conditional_branches :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "conditional",
		"condition": {"type": "greater",
			"left": {"type": "number", "value": 10},
			"right": {"type": "number", "value": 5}},
		"on_pass": {"type": "log", "message": "always"},
		"on_fail": {"type": "log", "message": "never"}}`)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	// The conditional and its condition vanish; only the taken log remains.
	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, machine.Kind.Log)
	message := program.strings[program.nodes[program.root].a]
	testing.expect_value(test, message, "always")
}

@(test)
collapse_folds_arrays_and_objects :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {
			"scores": {"type": "array", "items": [
				{"type": "sum",
					"left": {"type": "number", "value": 1},
					"right": {"type": "number", "value": 2}}]}}},
		"path": {"type": "string", "value": "scores.0"}}`)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	// get is pure, so the WHOLE expression folds to the number 3.
	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, machine.Kind.Number)
	testing.expect_value(test, program.nodes[program.root].value, 3)
}

@(test)
collapse_reports_a_guard_that_always_fails :: proc(test: ^testing.T) {
	source := `{
		"type": "guard",
		"condition": {"type": "greater",
			"left": {"type": "number", "value": 1},
			"right": {"type": "number", "value": 2}},
		"message": "one is never greater than two"}`
	_, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, !ok, "a deterministically failing guard must not compile")
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, "always fails") {
			found = true
		}
	}
	testing.expectf(test, found, "expected an always-fails problem, got %v", report.problems)
}

@(test)
collapse_reports_division_by_folded_zero :: proc(test: ^testing.T) {
	source := `{
		"type": "quotient",
		"left": {"type": "number", "value": 1},
		"right": {"type": "sum",
			"left": {"type": "number", "value": 2},
			"right": {"type": "number", "value": -2}}}`
	_, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, !ok, "a division by a folded zero must not compile")
}

@(test)
collapsed_programs_round_trip_and_run_identically :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "string", "value": "score"},
				"value": {"type": "sum",
					"left": {"type": "number", "value": 40},
					"right": {"type": "number", "value": 2}}},
			{"type": "context_get", "key": {"type": "string", "value": "score"}}
		]}`)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	binary := machine.encode(program)
	defer delete(binary)
	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None)
	defer machine.destroy(&loaded)

	value, run_error := machine.run(&loaded, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 42)

	// The pure sum folded: no Sum node ships.
	for node in loaded.nodes {
		testing.expect(test, node.kind != .Sum, "the pure sum must have folded away")
	}
}
