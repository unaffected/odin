package main

// ruthless — compile schemas, run programs.
//
//   ruthless compile <schema.json> [-o <program.rp>]
//   ruthless save <schema.json | program.rp> [key]
//   ruthless run <program.rp | schema.json | redis key>

import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

import "../compiler"
import "../engine"
import "../schema"
import "../tasks/codec"
import "../workspace"

main :: proc() {
	// Log to stderr — stdout carries only the program's produced value, so
	// `ruthless run … --json | jq` stays clean.
	context.logger = log.create_file_logger(os.stderr)

	arguments := os.args
	if len(arguments) < 3 {
		usage()
		os.exit(2)
	}

	switch arguments[1] {
	case "compile":
		compile_command(arguments[2:])
	case "save":
		save_command(arguments[2:])
	case "run":
		run_command(arguments[2:])
	case:
		usage()
		os.exit(2)
	}
}

usage :: proc() {
	fmt.eprintln("usage:")
	fmt.eprintln("  ruthless compile <schema.json> [-o <program.rp>] [--provenance <program.prov>]")
	fmt.eprintln("  ruthless save <schema.json | program.rp> [key]")
	fmt.eprintln("  ruthless run <program.rp | schema.json | redis key> [--provenance <program.prov>] [--workspace <workspace.db>] [--json]")
}

// Scans flags following the leading positional path argument. Recognizes
// "-o", "--provenance", and "--workspace" (each taking a value) and the
// valueless "--json"; unknown flags are ignored.
@(private = "file")
parse_flags :: proc(arguments: []string) -> (output_path: string, provenance_path: string, workspace_path: string, json_output: bool) {
	position := 1
	for position < len(arguments) {
		switch arguments[position] {
		case "-o":
			if position + 1 < len(arguments) {
				output_path = arguments[position + 1]
			}
			position += 2
		case "--provenance":
			if position + 1 < len(arguments) {
				provenance_path = arguments[position + 1]
			}
			position += 2
		case "--workspace":
			if position + 1 < len(arguments) {
				workspace_path = arguments[position + 1]
			}
			position += 2
		case "--json":
			json_output = true
			position += 1
		case:
			position += 1
		}
	}
	return
}

compile_command :: proc(arguments: []string) {
	schema_path := arguments[0]
	program_path, provenance_path, _, _ := parse_flags(arguments)
	if program_path == "" {
		if strings.has_suffix(schema_path, ".json") {
			program_path = fmt.tprintf("%s.rp", schema_path[:len(schema_path) - len(".json")])
		} else {
			program_path = fmt.tprintf("%s.rp", schema_path)
		}
	}

	// A compiled program is the loaded form of its own encoding, so its
	// backing buffer is exactly the file to write.
	provenance: [dynamic]schema.Provenance
	provenance_out: ^[dynamic]schema.Provenance
	if provenance_path != "" {
		provenance = make([dynamic]schema.Provenance)
		provenance_out = &provenance
	}
	defer {
		for entry in provenance {
			delete(entry.task)
			delete(entry.path)
		}
		delete(provenance)
	}

	program := compile_schema_file(schema_path, provenance_out)

	if write_error := os.write_entire_file(program_path, program.bytes); write_error != nil {
		fmt.eprintfln("error: cannot write %s: %v", program_path, write_error)
		os.exit(1)
	}
	if provenance_path != "" {
		write_provenance_sidecar(provenance_path, provenance[:])
	}
	fmt.printfln("compiled %s -> %s (%d nodes, %d bytes)", schema_path, program_path, len(program.nodes), len(program.bytes))
}

// index<TAB>task<TAB>path per line, index-aligned with the program's nodes.
@(private = "file")
write_provenance_sidecar :: proc(path: string, provenance: []schema.Provenance) {
	builder := strings.builder_make()
	defer strings.builder_destroy(&builder)
	for entry, index in provenance {
		fmt.sbprintfln(&builder, "%d\t%s\t%s", index, entry.task, entry.path)
	}
	if write_error := os.write_entire_file(path, transmute([]byte)strings.to_string(builder)); write_error != nil {
		fmt.eprintfln("error: cannot write %s: %v", path, write_error)
		os.exit(1)
	}
}

// Loads an "index<TAB>task<TAB>path"-per-line sidecar into an index-aligned
// slice; a gap (a missing index) leaves that entry zeroed.
@(private = "file")
load_provenance_sidecar :: proc(path: string) -> []schema.Provenance {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil {
		fmt.eprintfln("error: cannot read %s: %v", path, read_error)
		os.exit(1)
	}
	lines := strings.split_lines(string(data))
	entries := make([dynamic]schema.Provenance)
	for line in lines {
		if len(line) == 0 {
			continue
		}
		fields := strings.split_n(line, "\t", 3)
		if len(fields) != 3 {
			continue
		}
		index, parsed := strconv.parse_int(fields[0])
		if !parsed {
			continue
		}
		for len(entries) <= index {
			append(&entries, schema.Provenance{})
		}
		entries[index] = schema.Provenance{task = fields[1], path = fields[2]}
	}
	return entries[:]
}

// Compiles (or validates) a program and stores its exact bytes under a redis
// key — by default the file's stem, so `save examples/basics/fizzbuzz.json`
// lands at key "fizzbuzz" and `run fizzbuzz` executes it from redis.
save_command :: proc(arguments: []string) {
	path := arguments[0]
	key := ""
	if len(arguments) > 1 && !strings.has_prefix(arguments[1], "-") {
		key = arguments[1]
	}
	if key == "" {
		key = filepath.stem(filepath.base(path))
	}

	program_bytes: []byte
	switch {
	case strings.has_suffix(path, ".json"):
		program := compile_schema_file(path, nil)
		program_bytes = program.bytes
	case strings.has_suffix(path, ".rp"):
		data, read_error := os.read_entire_file(path, context.allocator)
		if read_error != nil {
			fmt.eprintfln("error: cannot read %s: %v", path, read_error)
			os.exit(1)
		}
		if _, load_error := engine.load(data); load_error != .None {
			fmt.eprintfln("error: invalid program %s: %v", path, load_error)
			os.exit(1)
		}
		program_bytes = data
	case:
		fmt.eprintfln("error: save expects a .json schema or .rp program, got %s", path)
		os.exit(1)
	}

	save_program_to_redis(key, program_bytes)
	fmt.printfln("saved %s -> redis key %q (%d bytes)", path, key, len(program_bytes))
}

run_command :: proc(arguments: []string) {
	path := arguments[0]
	_, provenance_path, workspace_path, json_output := parse_flags(arguments)
	if workspace_path == "" {
		workspace_path = ".workspaces/workspace.db"
	}

	provenance: []schema.Provenance
	if provenance_path != "" {
		provenance = load_provenance_sidecar(provenance_path)
	}

	// .json compiles, .rp loads from disk; anything else is a redis key and
	// the fetched bytes execute exactly as stored.
	program: engine.Program
	switch {
	case strings.has_suffix(path, ".json"):
		program = compile_schema_file(path, nil)
	case strings.has_suffix(path, ".rp"):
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
	case:
		data := fetch_program_from_redis(path)
		load_error: engine.Load_Error
		program, load_error = engine.load(data)
		if load_error != .None {
			fmt.eprintfln("error: invalid program at redis key %q: %v", path, load_error)
			os.exit(1)
		}
	}

	// Data tasks run against a SQLite workspace file, opened (or created)
	// only when the program actually contains one.
	application := cli_app()
	opened: ^workspace.Workspace
	if engine.uses_data(&program) {
		workspace_error: workspace.Workspace_Error
		if os.exists(workspace_path) {
			opened, workspace_error = workspace.open(workspace_path)
		} else {
			// filepath.dir returns a slice of workspace_path — nothing to free.
			directory := filepath.dir(workspace_path)
			if directory != "" && directory != "." && !os.exists(directory) {
				if make_error := os.make_directory(directory); make_error != nil {
					fmt.eprintfln("error: cannot create workspace directory %s: %v", directory, make_error)
					os.exit(1)
				}
			}
			opened, workspace_error = workspace.create(workspace_path)
		}
		if workspace_error != .None {
			fmt.eprintfln("error: cannot open workspace %s: %v", workspace_path, workspace_error)
			os.exit(1)
		}
		application.data = workspace.data_bridge(opened)
	}
	defer workspace.close(opened)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running_engine := engine.Engine {
		program     = &program,
		app        = application,
		run_context = &run_context,
	}
	defer delete(running_engine.frames)
	value, run_error := engine.run(&running_engine)
	if run_error == .Guard_Failed {
		fmt.eprintfln("error: guard failed: %s", running_engine.failed_guard_message)
		os.exit(1)
	}
	if run_error != .None {
		if provenance != nil && int(running_engine.failed_node) < len(provenance) {
			blamed := provenance[running_engine.failed_node]
			fmt.eprintfln("error in %s at %s (%v)", blamed.task, blamed.path, run_error)
		} else {
			fmt.eprintfln("error: run failed: %v", run_error)
		}
		os.exit(1)
	}

	if json_output {
		fmt.println(codec.print_json(value))
		return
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

compile_schema_file :: proc(path: string, provenance: ^[dynamic]schema.Provenance) -> engine.Program {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil {
		fmt.eprintfln("error: cannot read %s: %v", path, read_error)
		os.exit(1)
	}
	program, report, ok := compiler.compile(data, context.allocator, provenance)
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
