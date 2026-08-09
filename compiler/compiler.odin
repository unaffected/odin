package compiler

// The compiler turns blueprints (authored JSON) into programs (the binary
// artifact the machine runs) in three passes. Pass one — validate — checks
// the whole tree against each component's Specification and collects every
// problem into a Report, never just the first. Pass two — emit — runs only
// on a clean report, building nodes from JSON that is known to be valid, so
// it cannot fail. Pass three — collapse — pre-calculates pure branches into
// literal values and drops everything unreachable; a pure branch that
// deterministically fails is reported as a problem, not shipped.
//
// Importing the components package here is what registers every component's
// catalogs before main runs — so the CLI and tests are covered transitively.

import "core:encoding/json"

import "../blueprint"
import "../components"
import "../machine"

// Force the components package to link even though nothing here calls it
// directly: its @(init) registration is the point.
_ :: components

Report :: blueprint.Report
Problem :: blueprint.Problem
is_clean :: blueprint.is_clean
destroy_report :: blueprint.destroy_report

compile :: proc(source: []byte, allocator := context.allocator) -> (program: machine.Program, report: Report, ok: bool) {
	report = blueprint.make_report(allocator)

	document, parse_error := json.parse(source, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	if parse_error != .None {
		blueprint.report_invalid_json(&report, parse_error)
		return {}, report, false
	}

	blueprint.validate(&report, document, "$")
	if !blueprint.is_clean(report) {
		return {}, report, false
	}

	builder := blueprint.Builder {
		allocator    = allocator,
		nodes        = make([dynamic]machine.Node, allocator),
		children     = make([dynamic]u32, allocator),
		strings      = make([dynamic]string, allocator),
		string_index = make(map[string]u32, context.temp_allocator),
	}
	root := blueprint.emit(&builder, document)
	root = blueprint.collapse(&builder, root, &report)

	program = machine.Program {
		root     = root,
		nodes    = builder.nodes[:],
		children = builder.children[:],
		strings  = builder.strings[:],
	}

	if !blueprint.is_clean(report) {
		// Collapse proved a pure branch always fails; the blueprint is the
		// user's problem, not a program.
		machine.destroy(&program, allocator)
		return {}, report, false
	}

	// Validation cleared the tree and emit is postorder, so a failed
	// typecheck here is a compiler bug, not a user error.
	assert(machine.typecheck(program) == .None, "compiler emitted an invalid program")

	return program, report, true
}
