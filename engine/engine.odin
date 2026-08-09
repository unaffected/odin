package engine

// The engine is the runtime half of the platform. It loads programs — the
// compiled binary form of a schema — verifies them, and runs them.
//
// Layout of this package:
//
//   program.odin    Program, Node, Kind — the compiled form
//   type.odin       Type, Type_Kind, Property — structural output types
//   value.odin      Value, Log_Level — what resolution produces
//   host.odin       Host — the procs an app supplies for impure components
//   catalog.odin    the runtime catalog, registered by the components package
//   typecheck.odin  load-time typecheck of structure and types
//   resolve.odin    run-time resolution
//   verify.odin     run-time verification of component outputs
//   format.odin     the .rp binary format: encode and load
//
// The components themselves live in the components package — one file per
// component, grouped by domain. Import it (the compiler does) to register
// them.

Engine :: struct {
	program:              ^Program,
	host:                 Host,
	run_context:          ^Context, // nil is allowed: context components then fail with .Missing_Context
	frames:               [dynamic]Callback_Frame, // the $callback stack; reduce pushes and pops
	// The message of the guard that failed the run, for hosts and the CLI to
	// report. Empty unless run returned .Guard_Failed; points into the
	// program's string table.
	failed_guard_message: string,
}

// run accepts either a configured Engine or a bare program with a host.
run :: proc {
	run_engine,
	run_program,
}

run_engine :: proc(engine: ^Engine) -> (result: Value, error: Run_Error) {
	if engine.program == nil || len(engine.program.nodes) == 0 {
		return nil, .Invalid_Node
	}
	engine.failed_guard_message = ""
	return resolve(engine, engine.program.root)
}

// run_program is the whole-lifecycle entry: a fresh context per run,
// destroyed afterward. A middleware pipeline instead configures a Engine
// with a shared context and calls run_engine per program.
run_program :: proc(program: ^Program, host: Host) -> (result: Value, error: Run_Error) {
	fresh := make_context()
	defer destroy_context(&fresh)
	engine := Engine {
		program     = program,
		host        = host,
		run_context = &fresh,
	}
	defer delete(engine.frames)
	return run_engine(&engine)
}
