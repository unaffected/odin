package compiler

// The compiler turns schemas (authored JSON) into programs (the binary
// artifact the engine runs) in three passes. Pass one — validate — checks
// the whole tree against each component's Schema and collects every
// problem into a Report, never just the first. Pass two — emit — runs only
// on a clean report, building nodes from JSON that is known to be valid, so
// it cannot fail. Pass three — collapse — pre-calculates pure branches into
// literal values and drops everything unreachable; a pure branch that
// deterministically fails is reported as a problem, not shipped.
//
// Importing the components package here is what registers every component's
// catalogs before main runs — so the CLI and tests are covered transitively.

import "core:encoding/json"

import "../schema"
import "../components"
import "../engine"

// Force the components package to link even though nothing here calls it
// directly: its @(init) registration is the point.
_ :: components

Report :: schema.Report
Problem :: schema.Problem
is_clean :: schema.is_clean
destroy_report :: schema.destroy_report

compile :: proc(source: []byte, allocator := context.allocator) -> (program: engine.Program, report: Report, ok: bool) {
	report = schema.make_report(allocator)

	document, parse_error := json.parse(source, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	if parse_error != .None {
		schema.report_invalid_json(&report, parse_error)
		return {}, report, false
	}

	schema.validate(&report, document, "$")
	if !schema.is_clean(report) {
		return {}, report, false
	}

	builder := schema.Builder {
		allocator    = allocator,
		nodes        = make([dynamic]engine.Node, allocator),
		children     = make([dynamic]u32, allocator),
		strings      = make([dynamic]string, allocator),
		string_index = make(map[string]u32, context.temp_allocator),
	}
	root := schema.emit(&builder, document)
	root = schema.collapse(&builder, root, &report)

	program = engine.Program {
		root     = root,
		nodes    = builder.nodes[:],
		children = builder.children[:],
		strings  = builder.strings[:],
	}

	if !schema.is_clean(report) {
		// Collapse proved a pure branch always fails; the schema is the
		// user's problem, not a program.
		engine.destroy(&program, allocator)
		return {}, report, false
	}

	// Validation cleared the tree and emit is postorder, so a failed
	// typecheck here is a compiler bug, not a user error.
	assert(engine.typecheck(program) == .None, "compiler emitted an invalid program")

	return program, report, true
}
