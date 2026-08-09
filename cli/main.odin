package main

// ruthless — compile schemas, run programs.
//
//   ruthless compile <schema.json> [-o <program.rp>]
//   ruthless run <program.rp | schema.json>

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"

import "../compiler"
import "../engine"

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
	fmt.eprintln("  ruthless compile <schema.json> [-o <program.rp>]")
	fmt.eprintln("  ruthless run <program.rp | schema.json>")
}

compile_command :: proc(arguments: []string) {
	schema_path := arguments[0]
	program_path: string
	if len(arguments) == 3 && arguments[1] == "-o" {
		program_path = arguments[2]
	} else if strings.has_suffix(schema_path, ".json") {
		program_path = fmt.tprintf("%s.rp", schema_path[:len(schema_path) - len(".json")])
	} else {
		program_path = fmt.tprintf("%s.rp", schema_path)
	}

	// A compiled program is the loaded form of its own encoding, so its
	// backing buffer is exactly the file to write.
	program := compile_schema_file(schema_path)

	if write_error := os.write_entire_file(program_path, program.bytes); write_error != nil {
		fmt.eprintfln("error: cannot write %s: %v", program_path, write_error)
		os.exit(1)
	}
	fmt.printfln("compiled %s -> %s (%d nodes, %d bytes)", schema_path, program_path, len(program.nodes), len(program.bytes))
}

run_command :: proc(arguments: []string) {
	path := arguments[0]

	program: engine.Program
	if strings.has_suffix(path, ".json") {
		program = compile_schema_file(path)
	} else {
		data, read_error := os.read_entire_file(path, context.allocator)
		if read_error != nil {
			fmt.eprintfln("error: cannot read %s: %v", path, read_error)
			os.exit(1)
		}
		load_error: engine.Load_Error
		program, load_error = engine.load(data)
		if load_error != .None {
			fmt.eprintfln("error: invalid program %s: %v", path, load_error)
			os.exit(1)
		}
	}

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running_engine := engine.Engine {
		program     = &program,
		host        = cli_host(),
		run_context = &run_context,
	}
	defer delete(running_engine.frames)
	value, run_error := engine.run(&running_engine)
	if run_error == .Guard_Failed {
		fmt.eprintfln("error: guard failed: %s", running_engine.failed_guard_message)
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
	case []engine.Value:
		fmt.printfln("%v", produced)
	case map[string]engine.Value:
		fmt.printfln("%v", produced)
	case:
		fmt.println("null")
	}
}

compile_schema_file :: proc(path: string) -> engine.Program {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil {
		fmt.eprintfln("error: cannot read %s: %v", path, read_error)
		os.exit(1)
	}
	program, report, ok := compiler.compile(data)
	if !ok {
		count := len(report.problems)
		fmt.eprintfln("error: %s: the schema has %d %s.", path, count, count == 1 ? "problem" : "problems")
		for problem in report.problems {
			fmt.eprintln()
			fmt.eprintfln("  %s", problem.path)
			fmt.eprintfln("    %s", problem.message)
		}
		os.exit(1)
	}
	return program
}
