package compiler

// The workflow-component suite: dynamic .Any assignability, the context
// components, get, replace, reduce, and the codec components. Every test
// runs the full production pipeline: compile blueprint -> encode -> load
// binary -> run.

import "core:strings"
import "core:testing"

import "../machine"

// Full pipeline against the given host. Returned values are deep-cloned
// into the temp allocator so the caller never dangles.
@(private = "file")
run_with_host :: proc(
	test: ^testing.T,
	source: string,
	host: machine.Host,
	location := #caller_location,
) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer machine.destroy(&program)

	binary := machine.encode(program)
	defer delete(binary)

	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None, loc = location)
	if load_error != .None {
		return nil, .None
	}
	defer machine.destroy(&loaded)

	value, run_error = machine.run(&loaded, host)
	value = machine.clone_value(value, context.temp_allocator)
	return
}

@(private = "file")
run_source :: proc(
	test: ^testing.T,
	source: string,
	location := #caller_location,
) -> (value: machine.Value, run_error: machine.Run_Error) {
	return run_with_host(test, source, machine.Host{}, location)
}

// The blueprint must fail compilation with a problem mentioning fragment.
@(private = "file")
expect_problem :: proc(test: ^testing.T, source: string, fragment: string, location := #caller_location) {
	program, report, ok := compile(transmute([]byte)source)
	testing.expect(test, !ok, "expected compile to fail", loc = location)
	if ok {
		destroy_report(&report)
		machine.destroy(&program)
		return
	}
	defer destroy_report(&report)
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, fragment) {
			found = true
		}
	}
	testing.expectf(test, found, "no problem mentions %q in %v", fragment, report.problems, loc = location)
}

// --- .Any is bidirectionally assignable ---

@(test)
any_actual_feeds_typed_input :: proc(test: ^testing.T) {
	// A conditional whose branches disagree outputs .Any; sum must accept it
	// at author time and load time, and the value re-checks at run time.
	value, run_error := run_source(test, `{
		"type": "sum",
		"left": {"type": "conditional",
			"condition": {"type": "boolean", "value": true},
			"on_pass": {"type": "number", "value": 2},
			"on_fail": {"type": "string", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 5)
}

@(test)
any_actual_still_fails_at_run_time_when_wrong :: proc(test: ^testing.T) {
	// The same .Any hole taking the string branch: compiles, loads, and then
	// the run-time operand check catches it.
	_, run_error := run_source(test, `{
		"type": "sum",
		"left": {"type": "conditional",
			"condition": {"type": "boolean", "value": false},
			"on_pass": {"type": "number", "value": 2},
			"on_fail": {"type": "string", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`)
	testing.expect_value(test, run_error, machine.Run_Error.Type_Mismatch)
}
