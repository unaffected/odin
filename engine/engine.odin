package engine

// The engine is the runtime half of the platform. It loads programs — the
// compiled binary form of a schema — verifies them, and runs them.
//
// Layout of this package:
//
//   program.odin    Program, Node, Kind — the compiled form
//   type.odin       Type, Type_Kind, Property — structural output types
//   value.odin      Value, Log_Level — what resolution produces
//   app.odin       App — the procs an app supplies for impure tasks
//   catalog.odin    the runtime catalog, registered by the tasks package
//   typecheck.odin  load-time typecheck of structure and types
//   resolve.odin    run-time resolution
//   verify.odin     run-time verification of task outputs
//   spec.odin       value.verify's schema checks: the flat spec and the
//                   dynamic schema walk, and the findings both produce
//   format.odin     the .rp binary format: encode and load
//
// The tasks themselves live in the tasks package — one file per
// task, grouped by domain. Import it (the compiler does) to register
// them.

import "base:runtime"

// Sentinel for Engine.failed_node meaning no node has failed yet.
NO_FAILED_NODE :: max(u32)

Engine :: struct {
	program:              ^Program,
	app:                 App,
	run_context:          ^Context, // nil is allowed: context tasks then fail with .Missing_Context
	frames:               [dynamic]Callback_Frame, // the $callback stack; reduce pushes and pops
	// The message of the guard that failed the run, for apps and the CLI to
	// report. Empty unless run returned .Guard_Failed; points into the
	// program's string table.
	failed_guard_message: string,
	// The node whose resolve or verify first failed the run (innermost),
	// NO_FAILED_NODE while none has. For apps and the CLI to attribute
	// errors through authoring-side provenance.
	failed_node:          u32,
	// Structured validation findings accumulated over the run. See
	// finding.odin for the shape and append_finding/destroy_findings for
	// the allocator contract.
	findings:             [dynamic]Finding,
	// The allocator findings.odin pins the bag's storage and clones to.
	// run_engine sets this to context.allocator at the start of every run,
	// after destroying whatever the previous run left behind (so the
	// previous run's findings are freed with the allocator they were
	// actually made with, not whatever context.allocator happens to be
	// now). A bare Engine{} used without run_engine — as in tests — gets
	// it lazily, the same way, on its first append_finding call. Either
	// path pins one allocator for the bag's whole lifetime so append-time
	// and destroy-time can never diverge on ambient context.
	findings_allocator:   runtime.Allocator,
	// Resolved values, kept for the length of one run so a node reached
	// through several parents is computed once. Only nodes whose answer is
	// fixed by the run state may live here (ATTRIBUTE_RUN_STATE_DETERMINED);
	// see resolve.odin for what that buys and what invalidates it.
	memo:                 []Value,
	memo_epoch:           []u64, // the run state each memo entry was computed against
	memo_filled:          []bool,
	// Bumped by every change to run state: a context write, a callback frame
	// pushed or popped. A memo entry is good only while this has not moved.
	run_state_epoch:      u64,
}

// Records that run state changed, retiring every memo entry that was
// computed against the old state. Every mutation path must come through
// here — store_context, push_frame, and pop_frame below are the only ones,
// and tasks must use them rather than touching Context or frames directly.
invalidate_run_state :: proc(engine: ^Engine) {
	engine.run_state_epoch += 1
}

// Stores a value in the run context. The engine-level counterpart of
// store: same effect, plus the memo invalidation a context write implies.
store_context :: proc(engine: ^Engine, key: string, value: Value) {
	invalidate_run_state(engine)
	store(engine.run_context, key, value)
}

// Pushes a callback frame. Everything under it sees different $callback
// values, so this retires the memo just as a context write does.
push_frame :: proc(engine: ^Engine, frame: Callback_Frame) {
	invalidate_run_state(engine)
	append(&engine.frames, frame)
}

pop_frame :: proc(engine: ^Engine) {
	invalidate_run_state(engine)
	pop(&engine.frames)
}

// Fresh memo tables for a run. They hold values the run temp-allocated, so
// they are temp-allocated too: the cache cannot outlive what it caches, and
// no caller has to remember to release it.
@(private = "file")
reset_memo :: proc(engine: ^Engine) {
	node_count := len(engine.program.nodes)
	engine.memo = make([]Value, node_count, context.temp_allocator)
	engine.memo_epoch = make([]u64, node_count, context.temp_allocator)
	engine.memo_filled = make([]bool, node_count, context.temp_allocator)
}

// run accepts either a configured Engine or a bare program with a app.
run :: proc {
	run_engine,
	run_program,
}

run_engine :: proc(engine: ^Engine) -> (result: Value, error: Run_Error) {
	if engine.program == nil || len(engine.program.nodes) == 0 {
		return nil, .Invalid_Node
	}
	engine.failed_guard_message = ""
	engine.failed_node = NO_FAILED_NODE
	destroy_findings(engine)
	engine.findings_allocator = context.allocator
	// The memo holds values from this run only: they are temp-allocated,
	// and the run state they were computed against is gone.
	reset_memo(engine)
	engine.run_state_epoch = 0
	return resolve(engine, engine.program.root)
}

// run_program is the whole-lifecycle, fire-and-forget entry: a fresh
// context per run, destroyed afterward, and the same for the findings bag
// and the frame stack. Because it owns the Engine and destroys it, the
// findings a run produced are gone by the time it returns — it answers
// only with the root value and the run error.
//
// A caller who needs the findings (any validation run does: the bag IS the
// result) must configure its own Engine and call run_engine, which leaves
// the bag alive on that caller-owned Engine until the caller reads it and
// calls destroy_findings. A middleware pipeline does exactly that, with a
// shared context, one run_engine call per program.
run_program :: proc(program: ^Program, app: App) -> (result: Value, error: Run_Error) {
	fresh := make_context()
	defer destroy_context(&fresh)
	engine := Engine {
		program     = program,
		app        = app,
		run_context = &fresh,
	}
	defer delete(engine.frames)
	// The bag outlives the run but not this proc: without this, every
	// run_program over a program that appends findings leaks the bag.
	defer destroy_findings(&engine)
	return run_engine(&engine)
}
