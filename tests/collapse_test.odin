package tests

// The collapse pass: pure branches fold into literals, impure nodes and
// their ancestors survive, static conditionals pick their branch, dead
// nodes vanish, and deterministic failures become compile problems.

import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

@(private = "file")
compile_program :: proc(test: ^testing.T, source: string, location := #caller_location) -> (program: engine.Program, ok: bool) {
	compiled, report, compiled_ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, compiled_ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	return compiled, compiled_ok
}

// The number a folded Number node carries in its single operand.
@(private = "file")
literal_number :: proc(program: engine.Program, node: engine.Node) -> f64 {
	operand := program.operands[node.first]
	#partial switch engine.operand_tag(operand) {
	case .Const:
		return program.consts[engine.operand_payload(operand)]
	case .Immediate:
		return f64(engine.operand_payload(operand))
	}
	return 0
}

// The string a Text-ref operand names — used for Log messages here.
@(private = "file")
literal_text :: proc(program: engine.Program, node: engine.Node) -> string {
	operand := program.operands[node.first]
	if engine.operand_tag(operand) != .Text {
		return ""
	}
	return program.strings[engine.operand_payload(operand)]
}

@(test)
collapse_folds_pure_arithmetic_to_one_literal :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "number.sum",
		"left": {"type": "number.product",
			"left": {"type": "value.number", "value": 3},
			"right": {"type": "value.number", "value": 4}},
		"right": {"type": "value.number", "value": 5}}`)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, engine.Kind.Number)
	testing.expect_value(test, literal_number(program, program.nodes[program.root]), 17)
}

@(test)
collapse_keeps_impure_nodes_and_folds_their_operands :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "number.product",
		"left": {"type": "effect.random",
			"min": {"type": "value.number", "value": 1},
			"max": {"type": "number.sum",
				"left": {"type": "value.number", "value": 10},
				"right": {"type": "value.number", "value": 10}}},
		"right": {"type": "value.number", "value": 2}}`)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	// random survives with its two literal bounds (the max folded from
	// 10+10 to 20); the product and its literal 2 survive because one
	// operand is impure. Five nodes total.
	testing.expect_value(test, len(program.nodes), 5)
	testing.expect_value(test, program.nodes[program.root].kind, engine.Kind.Product)
	found_folded_maximum := false
	for node in program.nodes {
		if node.kind == .Number && literal_number(program, node) == 20 {
			found_folded_maximum = true
		}
		testing.expect(test, node.kind != .Sum, "the pure sum must have folded away")
	}
	testing.expect(test, found_folded_maximum, "random's maximum must fold to 20")
}

@(test)
collapse_picks_static_conditional_branches :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "flow.conditional",
		"condition": {"type": "guard.greater",
			"left": {"type": "value.number", "value": 10},
			"right": {"type": "value.number", "value": 5}},
		"on_pass": {"type": "effect.log", "message": "always"},
		"on_fail": {"type": "effect.log", "message": "never"}}`)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	// The conditional and its condition vanish; only the taken log remains.
	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, engine.Kind.Log)
	message := literal_text(program, program.nodes[program.root])
	testing.expect_value(test, message, "always")
}

@(test)
collapse_folds_arrays_and_objects :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "value.get",
		"value": {"type": "value.dictionary", "entries": {
			"scores": {"type": "value.list", "items": [
				{"type": "number.sum",
					"left": {"type": "value.number", "value": 1},
					"right": {"type": "value.number", "value": 2}}]}}},
		"path": {"type": "value.text", "value": "scores.0"}}`)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	// get is pure, so the WHOLE expression folds to the number 3.
	testing.expect_value(test, len(program.nodes), 1)
	testing.expect_value(test, program.nodes[program.root].kind, engine.Kind.Number)
	testing.expect_value(test, literal_number(program, program.nodes[program.root]), 3)
}

@(test)
collapse_reports_a_guard_that_always_fails :: proc(test: ^testing.T) {
	source := `{
		"type": "flow.guard",
		"condition": {"type": "guard.greater",
			"left": {"type": "value.number", "value": 1},
			"right": {"type": "value.number", "value": 2}},
		"message": "one is never greater than two"}`
	_, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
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
		"type": "number.quotient",
		"left": {"type": "value.number", "value": 1},
		"right": {"type": "number.sum",
			"left": {"type": "value.number", "value": 2},
			"right": {"type": "value.number", "value": -2}}}`
	_, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
	testing.expect(test, !ok, "a division by a folded zero must not compile")
}

@(test)
collapsed_programs_round_trip_and_run_identically :: proc(test: ^testing.T) {
	program, ok := compile_program(test, `{
		"type": "flow.sequence", "steps": [
			{"type": "context.set",
				"key": {"type": "value.text", "value": "score"},
				"value": {"type": "number.sum",
					"left": {"type": "value.number", "value": 40},
					"right": {"type": "value.number", "value": 2}}},
			{"type": "context.get", "key": {"type": "value.text", "value": "score"}}
		]}`)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	value, run_error := engine.run(&loaded, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 42)

	// The pure sum folded: no Sum node ships.
	for node in loaded.nodes {
		testing.expect(test, node.kind != .Sum, "the pure sum must have folded away")
	}
}
