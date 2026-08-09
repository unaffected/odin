package tests

// The AST is a DAG: the builder interns structurally identical subtrees, so
// writing the same thing twice compiles to one node with two parents. That
// makes programs smaller, and it makes the memo in resolve.odin matter —
// without it, a shared node would be recomputed once per parent.
//
// These tests pin both halves, and the invalidation rules that keep the
// memo honest when the run state moves underneath it.

import "core:fmt"
import "core:testing"

import "../compiler"
import "../engine"

@(private = "file")
compile_source :: proc(test: ^testing.T, source: string, location := #caller_location) -> engine.Program {
	program, report, ok := compiler.compile(transmute([]byte)source)
	if !ok {
		for problem in report.problems {
			testing.expectf(test, false, "%s: %s", problem.path, problem.message)
		}
		testing.fail_now(test, "the schema must compile", location)
	}
	return program
}

@(test)
identical_subtrees_compile_to_one_node :: proc(test: ^testing.T) {
	// The same comparison written twice. Interning gives the two `all`
	// operands the same node, so the second costs nothing.
	twice := compile_source(
		test,
		`{"type":"logic.all","conditions":[
			{"type":"guard.greater","left":{"type":"value.number","value":10},"right":{"type":"value.number","value":5}},
			{"type":"guard.greater","left":{"type":"value.number","value":10},"right":{"type":"value.number","value":5}}
		]}`,
	)
	defer engine.destroy(&twice)

	once := compile_source(
		test,
		`{"type":"logic.all","conditions":[
			{"type":"guard.greater","left":{"type":"value.number","value":10},"right":{"type":"value.number","value":5}}
		]}`,
	)
	defer engine.destroy(&once)

	testing.expectf(
		test,
		len(twice.nodes) == len(once.nodes),
		"writing a subtree twice must not cost a second node: %d versus %d",
		len(twice.nodes),
		len(once.nodes),
	)
}

@(test)
a_shared_node_is_resolved_once :: proc(test: ^testing.T) {
	// context.get is not pure, but it only reads run state, so it is
	// memoizable. Two identical reads intern to one node; the memo means
	// the engine resolves it once no matter how many parents reach it.
	program := compile_source(
		test,
		`{"type":"logic.all","conditions":[
			{"type":"guard.equal","left":{"type":"context.get","key":{"type":"value.text","value":"player"}},"right":{"type":"value.text","value":"ada"}},
			{"type":"guard.equal","left":{"type":"context.get","key":{"type":"value.text","value":"player"}},"right":{"type":"value.text","value":"ada"}}
		]}`,
	)
	defer engine.destroy(&program)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	engine.store(&run_context, "player", "ada")

	running := engine.Engine {
		program     = &program,
		run_context = &run_context,
	}
	defer delete(running.frames)
	defer engine.destroy_findings(&running)

	value, run_error := engine.run(&running)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)

	// Both guards interned to one node, so the whole program is one `all`
	// over a single guard over a single context read.
	shared := 0
	for node in program.nodes {
		if node.kind == .Context_Get {
			shared += 1
		}
	}
	testing.expect_value(test, shared, 1)
}

@(test)
a_context_write_retires_the_memo :: proc(test: ^testing.T) {
	// The memo is only valid while the run state holds still. A sequence
	// that reads a key, overwrites it, and reads it again must see both
	// values — if the second read returned the cached first one, the engine
	// would be reporting a value the context no longer holds.
	program := compile_source(
		test,
		`{"type":"flow.sequence","steps":[
			{"type":"context.set","key":{"type":"value.text","value":"seen"},"value":{"type":"context.get","key":{"type":"value.text","value":"player"}}},
			{"type":"context.set","key":{"type":"value.text","value":"player"},"value":{"type":"value.text","value":"grace"}},
			{"type":"context.get","key":{"type":"value.text","value":"player"}}
		]}`,
	)
	defer engine.destroy(&program)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	engine.store(&run_context, "player", "ada")

	running := engine.Engine {
		program     = &program,
		run_context = &run_context,
	}
	defer delete(running.frames)
	defer engine.destroy_findings(&running)

	value, run_error := engine.run(&running)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "grace")

	// And the first read, taken before the write, kept the old value.
	seen, present := run_context.entries["seen"]
	testing.expect(test, present, "the first read must have been stored")
	testing.expect_value(test, seen.(string), "ada")
}

@(test)
a_callback_frame_retires_the_memo :: proc(test: ^testing.T) {
	// Every iteration of a map pushes a new frame, so a $callback read
	// resolves to a different element each time even though the node — and
	// the context — never changed. Pushing a frame must invalidate the memo
	// for exactly this reason.
	program := compile_source(
		test,
		`{"type":"list.map","list":{"type":"value.list","items":[
			{"type":"value.number","value":1},
			{"type":"value.number","value":2},
			{"type":"value.number","value":3}
		]},"callback":{"type":"context.get","key":{"type":"value.text","value":"$callback.element"}}}`,
	)
	defer engine.destroy(&program)

	value, run_error := engine.run(&program, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)

	elements, is_list := value.([]engine.Value)
	testing.expect(test, is_list, "map produces a list")
	testing.expect_value(test, len(elements), 3)
	testing.expectf(
		test,
		elements[0].(f64) == 1 && elements[1].(f64) == 2 && elements[2].(f64) == 3,
		"each iteration must see its own element, got %v",
		fmt.tprintf("%v", elements),
	)
}

@(test)
an_impure_node_is_never_memoized :: proc(test: ^testing.T) {
	// effect.random is neither pure nor run-state determined: reached twice,
	// it must be resolved twice. Two identical random nodes intern to one
	// node, which is exactly the case a wrong memo would break — both
	// parents would see a single roll.
	program := compile_source(
		test,
		`{"type":"value.list","items":[
			{"type":"effect.random","min":{"type":"value.number","value":0},"max":{"type":"value.number","value":1000000}},
			{"type":"effect.random","min":{"type":"value.number","value":0},"max":{"type":"value.number","value":1000000}}
		]}`,
	)
	defer engine.destroy(&program)

	rolls := 0
	for node, index in program.nodes {
		if node.kind == .Random {
			rolls += 1
			testing.expect(
				test,
				!engine.node_is_run_state_determined(program, u32(index)),
				"a random roll must never be treated as reusable",
			)
		}
	}
	// The two rolls really did intern to one node — without this the test
	// would pass for the wrong reason, never exercising the memo at all.
	testing.expect_value(test, rolls, 1)

	// A counting App: every call answers one higher than the last, so the
	// two elements can only match if the engine resolved the node once and
	// handed the same roll to both parents.
	draws := 0
	app := engine.App {
		user = &draws,
		random = proc(user: rawptr, min, max: f64) -> (f64, bool) {
			count := (^int)(user)
			count^ += 1
			return f64(count^), true
		},
	}

	value, run_error := engine.run(&program, app)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	elements := value.([]engine.Value)
	testing.expect_value(test, draws, 2)
	testing.expectf(
		test,
		elements[0].(f64) != elements[1].(f64),
		"one node reached twice must roll twice, got %v and %v",
		elements[0].(f64),
		elements[1].(f64),
	)
}
