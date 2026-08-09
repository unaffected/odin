package machine

// The machine is the runtime half of the engine. It loads programs — the
// compiled binary form of a blueprint — verifies them, and runs them.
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

Machine :: struct {
	program:              ^Program,
	host:                 Host,
	// The message of the guard that failed the run, for hosts and the CLI to
	// report. Empty unless run returned .Guard_Failed; points into the
	// program's string table.
	failed_guard_message: string,
}

// run accepts either a configured Machine or a bare program with a host.
run :: proc {
	run_machine,
	run_program,
}

run_machine :: proc(machine: ^Machine) -> (result: Value, error: Run_Error) {
	if machine.program == nil || len(machine.program.nodes) == 0 {
		return nil, .Invalid_Node
	}
	machine.failed_guard_message = ""
	return resolve(machine, machine.program.root)
}

run_program :: proc(program: ^Program, host: Host) -> (result: Value, error: Run_Error) {
	machine := Machine {
		program = program,
		host    = host,
	}
	return run_machine(&machine)
}
