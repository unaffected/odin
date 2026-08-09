package tests

// Text kernel primitives: text.casing, text.charset, text.trimmed. Every
// row compiles a literal program, encodes, loads, and runs it — full
// pipeline, no shortcuts.

import "core:fmt"
import "core:testing"

import "../compiler"
import "../engine"

// Compiles, encodes, loads, and runs source, expecting a clean run and
// returning the boolean result. Replicated from alias_test.odin's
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
CHARSET_ROWS := []struct {
	value:    string,
	class:    string,
	expected: bool,
} {
	{"", "alpha", false},
	{"abcXYZ", "alpha", true},
	{"abc1", "alpha", false},
	{"", "alphanumeric", false},
	{"abc123", "alphanumeric", true},
	{"abc-123", "alphanumeric", false},
	{"", "digit", false},
	{"01239", "digit", true},
	{"012a9", "digit", false},
	{"", "hex", false},
	{"0123456789abcdefABCDEF", "hex", true},
	{"01g", "hex", false},
	{"", "base64", false},
	{"YQ==", "base64", true},
	{"=YQ=", "base64", false},
	{"YWJj", "base64", true},
	{"YQ=A", "base64", false},
	{"=", "base64", false},
	{"==", "base64", false},
	{"", "punctuation", false},
	{"!@#.,;", "punctuation", true},
	{"a!", "punctuation", false},
	{"", "whitespace", false},
	{" \t\n", "whitespace", true},
	{" x", "whitespace", false},
	{"", "printable", false},
	{"hello world 123!", "printable", true},
	{"hi\x01there", "printable", false},
	{"", "vowel", false},
	{"aeiouAEIOU", "vowel", true},
	{"aeiouX", "vowel", false},
	{"", "consonant", false},
	{"bcdfgBCDFG", "consonant", true},
	{"bcdA", "consonant", false},
}

@(test)
charset_tests_membership_of_the_named_class :: proc(test: ^testing.T) {
	for row in CHARSET_ROWS {
		source := fmt.tprintf(
			`{{"type": "text.charset", "value": {{"type": "value.text", "value": %q}}, "class": %q}}`,
			row.value,
			row.class,
		)
		testing.expectf(
			test,
			run_toggle(test, source) == row.expected,
			"text.charset(%q, %q): expected %v",
			row.value,
			row.class,
			row.expected,
		)
	}
}

@(private = "file")
CASING_ROWS := []struct {
	value:    string,
	casing:   string,
	expected: bool,
} {
	{"", "upper", false},
	{"HELLO", "upper", true},
	{"HELLo", "upper", false},
	{"", "lower", false},
	{"hello", "lower", true},
	{"hellO", "lower", false},
	{"123", "upper", false},
	{"123", "lower", false},
	{"", "title", false},
	{"Hello World", "title", true},
	{"Hello world", "title", false},
	{"Hello", "title", true},
	{"1b", "title", false},
	{"1B", "title", true},
}

@(test)
casing_tests_conformance_to_the_named_case :: proc(test: ^testing.T) {
	for row in CASING_ROWS {
		source := fmt.tprintf(
			`{{"type": "text.casing", "value": {{"type": "value.text", "value": %q}}, "casing": %q}}`,
			row.value,
			row.casing,
		)
		testing.expectf(
			test,
			run_toggle(test, source) == row.expected,
			"text.casing(%q, %q): expected %v",
			row.value,
			row.casing,
			row.expected,
		)
	}
}

@(test)
trimmed_tests_absence_of_leading_and_trailing_whitespace :: proc(test: ^testing.T) {
	testing.expect_value(test, run_toggle(test, `{"type": "text.trimmed", "value": {"type": "value.text", "value": ""}}`), false)
	testing.expect_value(test, run_toggle(test, `{"type": "text.trimmed", "value": {"type": "value.text", "value": " x"}}`), false)
	testing.expect_value(test, run_toggle(test, `{"type": "text.trimmed", "value": {"type": "value.text", "value": "x "}}`), false)
	testing.expect_value(test, run_toggle(test, `{"type": "text.trimmed", "value": {"type": "value.text", "value": "x"}}`), true)
	testing.expect_value(test, run_toggle(test, `{"type": "text.trimmed", "value": {"type": "value.text", "value": "x y"}}`), true)
}

// One alias-level check: text.alpha behaves as text.charset bound to the
// "alpha" class, run-level (not just byte-identical compilation, though
// the alias machinery guarantees that too — see alias_test.odin).
@(test)
text_alpha_alias_behaves_as_charset_alpha :: proc(test: ^testing.T) {
	testing.expect_value(test, run_toggle(test, `{"type": "text.alpha", "value": {"type": "value.text", "value": "abcXYZ"}}`), true)
	testing.expect_value(test, run_toggle(test, `{"type": "text.alpha", "value": {"type": "value.text", "value": "abc1"}}`), false)
	testing.expect_value(test, run_toggle(test, `{"type": "text.title_case", "value": {"type": "value.text", "value": "Hello World"}}`), true)
	testing.expect_value(test, run_toggle(test, `{"type": "text.title_case", "value": {"type": "value.text", "value": "Hello world"}}`), false)
}
