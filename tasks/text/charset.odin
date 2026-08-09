package text

// charset — value: text, class: choice — outputs a toggle: whether the
// text is non-empty and every rune belongs to the named class. Classes are
// ASCII semantics except printable, which accepts any non-control rune.
// base64 accepts A-Z a-z 0-9 + / with optional trailing `=` padding only
// (padding may only appear at the end, at most two characters).

import "core:encoding/json"
import "core:unicode"

import "../../schema"
import "../../engine"

// Choice names, in the order their index is encoded as the immediate
// operand.
//
// Order is load-bearing: the schema's inline `choices` literal below
// (input field "class") must list these same names in this same order —
// it cannot reference this global directly (see tasks/value/is_type.odin
// for why). Keep both lists in sync by hand.
CHARSET_CHOICES := []string {
	"alpha",
	"alphanumeric",
	"digit",
	"hex",
	"base64",
	"punctuation",
	"whitespace",
	"printable",
	"vowel",
	"consonant",
	"control",
	"graphical",
}

schema_text_charset := schema.Schema {
	id          = .Charset,
	name        = "text.charset",
	description = "Whether the text is non-empty and every rune belongs to the named class.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		// Keep in sync with CHARSET_CHOICES above (same names, same order —
		// choice index becomes the immediate operand compile/typecheck/
		// resolve decode against CHARSET_CHOICES).
		{
			name = "class",
			description = "The character class to test for.",
			shape = .Choice,
			choices = {
				"alpha",
				"alphanumeric",
				"digit",
				"hex",
				"base64",
				"punctuation",
				"whitespace",
				"printable",
				"vowel",
				"consonant",
				"control",
				"graphical",
			},
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_charset,
	compile     = compile_text_charset,
	typecheck   = typecheck_text_charset,
	resolve     = resolve_text_charset,
	verify      = verify_text_charset,
	pure        = true,
}

validate_text_charset :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_charset)
	return {type = {kind = .Toggle}}
}

compile_text_charset :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	class := schema.text_of(object, "class")
	choice_index := u32(0)
	for choice, position in CHARSET_CHOICES {
		if choice == class {
			choice_index = u32(position)
			break
		}
	}
	return schema.push(builder, schema_text_charset.id, engine.node_operand(value), engine.immediate_operand(choice_index))
}

typecheck_text_charset :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	value := engine.node_ref(operands[0]) or_return
	if types[value].kind != .Text && types[value].kind != .Any {
		return .Type_Error
	}
	choice_index := engine.immediate(operands[1]) or_return
	if choice_index >= u32(len(CHARSET_CHOICES)) {
		return .Invalid_Operand
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_text_charset :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if value == "" {
		return false, .None
	}
	choice_index := engine.operand_payload(operands[1])
	class := CHARSET_CHOICES[choice_index]
	if class == "base64" {
		return is_base64(value), .None
	}
	for r in value {
		if !rune_in_class(r, class) {
			return false, .None
		}
	}
	return true, .None
}

verify_text_charset :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}

@(private = "file")
is_ascii_alpha :: proc(r: rune) -> bool {
	return (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z')
}

@(private = "file")
is_ascii_digit :: proc(r: rune) -> bool {
	return r >= '0' && r <= '9'
}

@(private = "file")
is_ascii_vowel :: proc(r: rune) -> bool {
	switch r {
	case 'a', 'e', 'i', 'o', 'u', 'A', 'E', 'I', 'O', 'U':
		return true
	}
	return false
}

@(private = "file")
rune_in_class :: proc(r: rune, class: string) -> bool {
	switch class {
	case "alpha":
		return is_ascii_alpha(r)
	case "alphanumeric":
		return is_ascii_alpha(r) || is_ascii_digit(r)
	case "digit":
		return is_ascii_digit(r)
	case "hex":
		return is_ascii_digit(r) || (r >= 'a' && r <= 'f') || (r >= 'A' && r <= 'F')
	case "punctuation":
		return r >= 0x21 && r <= 0x7e && !is_ascii_alpha(r) && !is_ascii_digit(r)
	case "whitespace":
		return r == ' ' || r == '\t' || r == '\n' || r == '\r' || r == '\v' || r == '\f'
	case "printable":
		return !unicode.is_control(r)
	case "vowel":
		return is_ascii_vowel(r)
	case "consonant":
		return is_ascii_alpha(r) && !is_ascii_vowel(r)
	case "control":
		return r < 0x20 || r == 0x7f
	case "graphical":
		return !unicode.is_control(r) && r != ' '
	}
	return false
}

// A base64 alphabet character (A-Z a-z 0-9 + /); padding is handled
// separately by is_base64.
@(private = "file")
is_base64_alphabet :: proc(r: rune) -> bool {
	return is_ascii_alpha(r) || is_ascii_digit(r) || r == '+' || r == '/'
}

// True when value is entirely base64-alphabet characters, with at most two
// trailing `=` padding characters and no non-padding character following a
// padding character. Padding-only strings ("=", "==") are rejected: at
// least one alphabet character must precede any padding.
@(private = "file")
is_base64 :: proc(value: string) -> bool {
	padding := 0
	seen_padding := false
	alphabet_runes := 0
	for r in value {
		if r == '=' {
			seen_padding = true
			padding += 1
			if padding > 2 {
				return false
			}
			continue
		}
		if seen_padding {
			return false
		}
		if !is_base64_alphabet(r) {
			return false
		}
		alphabet_runes += 1
	}
	return alphabet_runes > 0
}
