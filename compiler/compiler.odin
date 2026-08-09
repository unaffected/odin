package compiler

// The compiler turns schemas (authored JSON) into programs (the binary
// artifact the engine runs) in three passes. Pass one — validate — checks
// the whole tree against each task's Schema and collects every
// problem into a Report, never just the first. Pass two — emit — runs only
// on a clean report, building nodes from JSON that is known to be valid, so
// it cannot fail. Pass three — collapse — pre-calculates pure branches into
// literal values and drops everything unreachable; a pure branch that
// deterministically fails is reported as a problem, not shipped.
//
// The returned program is the loaded form of its own encoding: compile
// encodes the builder's pools and loads the result, so what tests run is
// byte-for-byte what ships, and destroy works the same on every program.
//
// Importing the tasks package here is what registers every task's
// catalogs before main runs — so the CLI and tests are covered transitively.

import "core:encoding/json"
import "core:strings"

import "../engine"
import "../schema"
import "../tasks"

// Force the tasks package to link even though nothing here calls it
// directly: its @(init) registration is the point.
_ :: tasks

Report :: schema.Report
Problem :: schema.Problem
Provenance :: schema.Provenance
is_clean :: schema.is_clean
destroy_report :: schema.destroy_report

compile :: proc(source: []byte, allocator := context.allocator, provenance: ^[dynamic]schema.Provenance = nil) -> (program: engine.Program, report: Report, ok: bool) {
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

	builder := schema.make_builder(allocator)
	defer schema.destroy_builder(&builder)
	builder.record = provenance != nil
	if builder.record {
		builder.provenance = make([dynamic]schema.Provenance, allocator)
	}
	root := schema.emit(&builder, document)
	root = schema.collapse(&builder, root, &report)

	if !schema.is_clean(report) {
		// Collapse proved a pure branch always fails; the schema is the
		// user's problem, not a program.
		return {}, report, false
	}

	view := engine.Program {
		root     = root,
		nodes    = builder.nodes[:],
		operands = builder.operands[:],
		consts   = builder.consts[:],
		strings  = builder.strings[:],
	}

	// Validation cleared the tree and emit is postorder, so a failed
	// typecheck here — encode runs it — is a compiler bug, not a user
	// error.
	binary, encode_error := engine.encode(view, allocator)
	assert(encode_error == .None, "compiler emitted an invalid program")

	// These are bytes this process produced a statement ago, and encode
	// refuses to emit anything it has not typechecked — so the load is here
	// to build the zero-copy view, not to re-prove the program. Trusting it
	// is what keeps compilation from typechecking every schema twice.
	load_error: engine.Load_Error
	program, load_error = engine.load(binary, .Trusted, .Owned, allocator)
	assert(load_error == .None, "compiler encoded an unloadable program")

	if provenance != nil {
		for entry in builder.provenance {
			append(provenance, schema.Provenance{
				task = strings.clone(entry.task, allocator),
				path = strings.clone(entry.path, allocator),
			})
		}
	}

	return program, report, true
}
