package tests

// text.checksum: luhn, mod11 (ISBN-10), mod97 (IBAN/ISO 7064), verhoeff.
// Every row compiles a literal program, encodes, loads, and runs it —
// full pipeline, no shortcuts. Vectors verified against a reference
// Python implementation of each algorithm before being hardcoded here
// (see task-13-report.md for the verification transcript).

import "core:fmt"
import "core:testing"

import "../compiler"
import "../engine"

// Compiles, encodes, loads, and runs source, expecting a clean run and
// returning the boolean result. Replicated from text_kernel_test.odin's
// file-private helper of the same name and shape.
@(private = "file")
run_toggle :: proc(t: ^testing.T, source: string, location := #caller_location) -> bool {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(t, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return false
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(t, encode_error, engine.Load_Error.None, loc = location)

	loaded, load_error := engine.load(binary)
	testing.expect_value(t, load_error, engine.Load_Error.None, loc = location)
	defer engine.destroy(&loaded)

	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running_engine := engine.Engine {
		program     = &loaded,
		host        = engine.default_host(),
		run_context = &run_context,
	}
	defer delete(running_engine.frames)
	value, run_error := engine.run(&running_engine)
	testing.expect_value(t, run_error, engine.Run_Error.None, loc = location)
	result, is_toggle := value.(bool)
	testing.expect(t, is_toggle, loc = location)
	return result
}

@(private = "file")
CHECKSUM_ROWS := []struct {
	value:     string,
	algorithm: string,
	expected:  bool,
} {
	// luhn — digits only, stripped of spaces/hyphens first.
	{"", "luhn", false},
	{"79927398713", "luhn", true},
	{"79927398710", "luhn", false},
	{"4532 0151 1283 0366", "luhn", true},
	{"4532-0151-1283-0366", "luhn", true},
	{"abc", "luhn", false},

	// mod11 — ISBN-10 convention; trailing X/x means 10.
	{"", "mod11", false},
	{"0306406152", "mod11", true},
	{"097522980X", "mod11", true},
	{"097522980x", "mod11", true},
	{"0306406153", "mod11", false},
	{"03064061X2", "mod11", false},
	{"030640615", "mod11", false},

	// mod97 — IBAN / ISO 7064.
	{"", "mod97", false},
	{"GB82WEST12345698765432", "mod97", true},
	{"GB82WEST12345698765431", "mod97", false},
	{"gb82west12345698765432", "mod97", true},
	{"GB!2WEST12345698765432", "mod97", false},

	// verhoeff — digits only.
	{"", "verhoeff", false},
	{"2363", "verhoeff", true},
	{"2364", "verhoeff", false},
	{"236a", "verhoeff", false},
}

@(test)
checksum_tests_the_named_algorithm :: proc(test: ^testing.T) {
	for row in CHECKSUM_ROWS {
		source := fmt.tprintf(
			`{{"type": "text.checksum", "value": {{"type": "value.text", "value": %q}}, "algorithm": %q}}`,
			row.value,
			row.algorithm,
		)
		testing.expectf(
			test,
			run_toggle(test, source) == row.expected,
			"text.checksum(%q, %q): expected %v",
			row.value,
			row.algorithm,
			row.expected,
		)
	}
}
