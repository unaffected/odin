package tests

import "core:slice"
import "core:testing"

import "../compiler"
import "../engine"
import "../schema"

// A run error inside an alias-expanded node names the authored alias and
// its document path.
//
// number.even binds "divisor" (to 2) and leaves "value" open. Feeding a
// missing context key as "value" resolves to null at run time, so the
// underlying number.multiple_of's own resolve fails with .Type_Mismatch
// when it type-checks the "value" operand — a genuine run error inside the
// alias-expanded node, not a folded literal (context.get is impure) and
// not a deeper child failure (context.get itself succeeds with a null
// value; there is no fallback). The blamed node's authored identity is the
// alias, "number.even", at "$" — not the concrete "number.multiple_of" it
// erased to.
@(test)
test_run_error_attributes_to_authored_alias :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.even",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "missing"}}
	}`), context.allocator, &provenance)
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	testing.expect_value(t, len(provenance), len(program.nodes))

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running := engine.Engine {
		program     = &program,
		host        = engine.default_host(),
		run_context = &run_context,
	}
	defer delete(running.frames)
	_, run_error := engine.run(&running)
	testing.expect(t, run_error != .None)
	testing.expect(t, running.failed_node != engine.NO_FAILED_NODE)
	blamed := provenance[running.failed_node]
	// The failing node is the number.even alias the author wrote:
	testing.expect_value(t, blamed.task, "number.even")
	testing.expect_value(t, blamed.path, "$")
}

// A bound field's synthesized literal — the author never wrote it, an
// alias binding invented it — stamps as the alias that bound it, at the
// alias's own path, not as the concrete value.* wrapper the binding
// mechanism used to encode it.
//
// number.even binds "divisor" to 2, so its expansion contains a
// value.number(2) node the author never authored directly. Its provenance
// must read {task: "number.even", path: "$"} — same as the multiple_of
// node it's a child of — not {task: "value.number", path: "$.divisor"}.
@(test)
test_bound_literal_carries_authored_alias_name :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.even",
		"value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`), context.allocator, &provenance)
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	testing.expect_value(t, len(provenance), len(program.nodes))

	divisor_index := -1
	for node, index in program.nodes {
		if node.kind == .Number {
			divisor_index = index
			break
		}
	}
	testing.expect(t, divisor_index >= 0)
	blamed := provenance[divisor_index]
	testing.expect_value(t, blamed.task, "number.even")
	testing.expect_value(t, blamed.path, "$")
}

// A node emitted by alias/composite expansion is stamped with the authored name.
@(test)
test_expansion_nodes_carry_authored_name :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`), context.allocator, &provenance)
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	// The root .Is_Type node was authored as "number.is_number" at "$".
	root := provenance[program.root]
	testing.expect_value(t, root.task, "number.is_number")
	testing.expect_value(t, root.path, "$")
}

// Serving binaries carry zero provenance bytes: compiling with and without
// the side artifact yields identical bytes.
@(test)
test_serving_binary_free_of_provenance :: proc(t: ^testing.T) {
	source := transmute([]byte)string(`{"type": "number.sum", "left": {"type": "value.number", "value": 1}, "right": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}}`)
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}
	with, report_a, _ := compiler.compile(source, context.allocator, &provenance)
	without, report_b, _ := compiler.compile(source)
	defer {
		compiler.destroy_report(&report_a)
		compiler.destroy_report(&report_b)
		engine.destroy(&with)
		engine.destroy(&without)
	}
	testing.expect(t, slice.equal(with.bytes, without.bytes))
}
