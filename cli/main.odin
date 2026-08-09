package main

// ruthless — compile blueprints, run programs.
//
//   ruthless compile <blueprint.json> [-o <program.rp>]
//   ruthless run <program.rp | blueprint.json>

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"

import "../compiler"
import "../machine"

main :: proc() {
	context.logger = log.create_console_logger()

	arguments := os.args
	if len(arguments) < 3 {
		usage()
		os.exit(2)
	}

	switch arguments[1] {
	case "compile":
		compile_command(arguments[2:])
	case "run":
		run_command(arguments[2:])
	case:
		usage()
		os.exit(2)
	}
}

usage :: proc() {
	fmt.eprintln("usage:")
	fmt.eprintln("  ruthless compile <blueprint.json> [-o <program.rp>]")
	fmt.eprintln("  ruthless run <program.rp | blueprint.json>")
}

compile_command :: proc(arguments: []string) {
	blueprint_path := arguments[0]
	program_path: string
	if len(arguments) == 3 && arguments[1] == "-o" {
		program_path = arguments[2]
	} else if strings.has_suffix(blueprint_path, ".json") {
		program_path = fmt.tprintf("%s.rp", blueprint_path[:len(blueprint_path) - len(".json")])
	} else {
		program_path = fmt.tprintf("%s.rp", blueprint_path)
	}

	program := compile_blueprint_file(blueprint_path)
	binary := machine.encode(program)

	if write_error := os.write_entire_file(program_path, binary); write_error != nil {
		fmt.eprintfln("error: cannot write %s: %v", program_path, write_error)
		os.exit(1)
	}
	fmt.printfln("compiled %s -> %s (%d nodes, %d bytes)", blueprint_path, program_path, len(program.nodes), len(binary))
}

run_command :: proc(arguments: []string) {
	path := arguments[0]

	program: machine.Program
	if strings.has_suffix(path, ".json") {
		program = compile_blueprint_file(path)
	} else {
		data, read_error := os.read_entire_file(path, context.allocator)
		if read_error != nil {
			fmt.eprintfln("error: cannot read %s: %v", path, read_error)
			os.exit(1)
		}
		load_error: machine.Load_Error
		program, load_error = machine.load(data)
		if load_error != .None {
			fmt.eprintfln("error: invalid program %s: %v", path, load_error)
			os.exit(1)
		}
	}

	run_context := machine.make_context()
	defer machine.destroy_context(&run_context)
	running_machine := machine.Machine {
		program     = &program,
		host        = cli_host(),
		run_context = &run_context,
	}
	defer delete(running_machine.frames)
	value, run_error := machine.run(&running_machine)
	if run_error == .Guard_Failed {
		fmt.eprintfln("error: guard failed: %s", running_machine.failed_guard_message)
		os.exit(1)
	}
	if run_error != .None {
		fmt.eprintfln("error: run failed: %v", run_error)
		os.exit(1)
	}

	switch produced in value {
	case f64:
		fmt.printfln("%v", produced)
	case bool:
		fmt.printfln("%v", produced)
	case string:
		fmt.printfln("%s", produced)
	case []machine.Value:
		fmt.printfln("%v", produced)
	case map[string]machine.Value:
		fmt.printfln("%v", produced)
	case:
		fmt.println("null")
	}
}

compile_blueprint_file :: proc(path: string) -> machine.Program {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil {
		fmt.eprintfln("error: cannot read %s: %v", path, read_error)
		os.exit(1)
	}
	program, report, ok := compiler.compile(data)
	if !ok {
		count := len(report.problems)
		fmt.eprintfln("error: %s: the blueprint has %d %s.", path, count, count == 1 ? "problem" : "problems")
		for problem in report.problems {
			fmt.eprintln()
			fmt.eprintfln("  %s", problem.path)
			fmt.eprintfln("    %s", problem.message)
		}
		os.exit(1)
	}
	return program
}
