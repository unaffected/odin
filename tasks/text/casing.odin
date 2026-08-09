package text

// casing — value: text, casing: choice — outputs a toggle: whether every
// cased letter in the text conforms to the named casing. A string with no
// cased letters answers false (matching Respect's lowercase/uppercase).
// Title casing requires each space-separated word's FIRST CASED letter
// (not necessarily the word's first rune — a leading digit or other
// uncased rune does not count) to be uppercase, and every cased letter
// after it to be lowercase. So "1b" is false (the word's first cased
// letter, 'b', is lowercase) and "1B" is true.

import "core:encoding/json"
import "core:unicode"

import "../../schema"
import "../../engine"

// Choice names, in the order their index is encoded as the immediate
// operand.
//
// Order is load-bearing: the schema's inline `choices` literal below
// (input field "casing") must list these same names in this same order —
// it cannot reference this global directly (see tasks/value/is_type.odin
// for why). Keep both lists in sync by hand.
CASING_CHOICES := []string{"upper", "lower", "title"}

schema_text_casing := schema.Schema {
	id          = .Casing,
	name        = "text.casing",
	description = "Whether every cased letter in the text conforms to the named casing.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		// Keep in sync with CASING_CHOICES above (same names, same order —
		// choice index becomes the immediate operand compile/typecheck/
		// resolve decode against CASING_CHOICES).
		{name = "casing", description = "The casing to test for.", shape = .Choice, choices = {"upper", "lower", "title"}},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_casing,
	compile     = compile_text_casing,
	typecheck   = typecheck_text_casing,
	resolve     = resolve_text_casing,
	verify      = verify_text_casing,
	pure        = true,
}

validate_text_casing :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_casing)
	return {type = {kind = .Toggle}}
}

compile_text_casing :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	casing := schema.text_of(object, "casing")
	choice_index := u32(0)
	for choice, position in CASING_CHOICES {
		if choice == casing {
			choice_index = u32(position)
			break
		}
	}
	return schema.push(builder, schema_text_casing.id, engine.node_operand(value), engine.immediate_operand(choice_index))
}

typecheck_text_casing :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	value := engine.node_ref(operands[0]) or_return
	if types[value].kind != .Text && types[value].kind != .Any {
		return .Type_Error
	}
	choice_index := engine.immediate(operands[1]) or_return
	if choice_index >= u32(len(CASING_CHOICES)) {
		return .Invalid_Operand
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_text_casing :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	choice_index := engine.operand_payload(operands[1])
	switch CASING_CHOICES[choice_index] {
	case "upper":
		return conforms_to_case(value, true), .None
	case "lower":
		return conforms_to_case(value, false), .None
	case "title":
		return conforms_to_title_case(value), .None
	}
	return false, .None
}

verify_text_casing :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}

// True when every cased rune in value matches want_upper and at least one
// cased rune is present.
@(private = "file")
conforms_to_case :: proc(value: string, want_upper: bool) -> bool {
	has_cased := false
	for r in value {
		if unicode.is_upper(r) {
			has_cased = true
			if !want_upper {
				return false
			}
		} else if unicode.is_lower(r) {
			has_cased = true
			if want_upper {
				return false
			}
		}
	}
	return has_cased
}

// True when every space-separated word's first cased letter is uppercase
// and every cased letter after it is lowercase, and at least one cased
// rune is present overall. A word's first cased letter need not be the
// word's first rune — leading digits or other uncased runes are skipped
// over when looking for it.
@(private = "file")
conforms_to_title_case :: proc(value: string) -> bool {
	has_cased := false
	found_first_cased_in_word := false
	for r in value {
		if r == ' ' {
			found_first_cased_in_word = false
			continue
		}
		is_upper := unicode.is_upper(r)
		is_lower := unicode.is_lower(r)
		if !is_upper && !is_lower {
			continue
		}
		has_cased = true
		if !found_first_cased_in_word {
			found_first_cased_in_word = true
			if is_lower {
				return false
			}
		} else if is_upper {
			return false
		}
	}
	return has_cased
}
