package text

// checksum — value: text, algorithm: choice — outputs a toggle: whether the
// text (spaces and hyphens stripped) satisfies the named checksum
// algorithm. An empty or otherwise-invalid remainder answers false; this
// task never runs an error, it only ever answers true or false.
//
// luhn: digits only. From the right, double every second digit,
// subtracting 9 when the doubled value exceeds 9; valid when the sum is a
// multiple of 10.
//
// mod11: the ISBN-10 convention. Exactly 10 characters, positions weighted
// 10..1 left to right; the final character may be X/x meaning 10 (X is
// accepted only as the final character, and only for mod11). Valid when
// the weighted sum is a multiple of 11.
//
// mod97: ISO 7064 / IBAN. The first four characters move to the end,
// letters A-Z (case-insensitive; allowed only for mod97) map to 10-35 and
// digits stay as themselves; the remainder is folded in incrementally,
// one decimal digit of the expanded string at a time
// (`remainder = (remainder * 10 + digit) % 97`). Valid when the final
// remainder is 1.
//
// verhoeff: digits only. The standard d (10x10 multiplication), p (8x10
// permutation), and inv (10-entry inverse) tables; valid when folding the
// d/p tables over the digits from the right yields checksum 0.
//
// ean13: digits only, exactly 13 of them. From the left, weight the first
// 12 digits 1,3,1,3,... ; valid when (sum of weighted digits + the 13th
// digit) is a multiple of 10. This is the EAN-13 / ISBN-13 convention —
// text.isbn's "13" edition rides on it.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

// Choice names, in the order their index is encoded as the immediate
// operand.
//
// Order is load-bearing: the schema's inline `choices` literal below
// (input field "algorithm") must list these same names in this same
// order — it cannot reference this global directly (see
// tasks/value/is_type.odin for why). Keep both lists in sync by hand.
CHECKSUM_CHOICES := []string{"luhn", "mod11", "mod97", "verhoeff", "ean13"}

// The immediate operand for a named algorithm — shared by this task's own
// compile and by any composite (credit_card, iban, isbn, imei, ...) that
// emits a text.checksum node directly instead of authoring JSON for it.
// 0 (luhn's own index) on an unknown name is never reached: every caller
// passes one of CHECKSUM_CHOICES's own entries.
checksum_choice_index :: proc(algorithm: string) -> u32 {
	for choice, position in CHECKSUM_CHOICES {
		if choice == algorithm {
			return u32(position)
		}
	}
	return 0
}

schema_text_checksum := schema.Schema {
	id          = .Checksum,
	name        = "text.checksum",
	description = "Whether the text (spaces and hyphens stripped) satisfies the named checksum algorithm.",
	input       = {
		{name = "value", description = "The text to check.", shape = .Task, produces = {kind = .Text}},
		// Keep in sync with CHECKSUM_CHOICES above (same names, same order —
		// choice index becomes the immediate operand compile/typecheck/
		// resolve decode against CHECKSUM_CHOICES).
		{
			name = "algorithm",
			description = "The checksum algorithm to check against.",
			shape = .Choice,
			choices = {"luhn", "mod11", "mod97", "verhoeff", "ean13"},
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_checksum,
	compile     = compile_text_checksum,
	typecheck   = typecheck_text_checksum,
	resolve     = resolve_text_checksum,
	verify      = verify_text_checksum,
	pure        = true,
}

validate_text_checksum :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_checksum)
	return {type = {kind = .Toggle}}
}

compile_text_checksum :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	algorithm := schema.text_of(object, "algorithm")
	return schema.push(builder, schema_text_checksum.id, engine.node_operand(value), engine.immediate_operand(checksum_choice_index(algorithm)))
}

typecheck_text_checksum :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	value := engine.node_ref(operands[0]) or_return
	if types[value].kind != .Text && types[value].kind != .Any {
		return .Type_Error
	}
	choice_index := engine.immediate(operands[1]) or_return
	if choice_index >= u32(len(CHECKSUM_CHOICES)) {
		return .Invalid_Operand
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_text_checksum :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	choice_index := engine.operand_payload(operands[1])
	algorithm := CHECKSUM_CHOICES[choice_index]

	builder := strings.builder_make(context.temp_allocator)
	for r in value {
		if r == ' ' || r == '-' {
			continue
		}
		strings.write_rune(&builder, r)
	}
	stripped := strings.to_string(builder)
	if stripped == "" {
		return false, .None
	}

	switch algorithm {
	case "luhn":
		return luhn_valid(stripped), .None
	case "mod11":
		return mod11_valid(stripped), .None
	case "mod97":
		return mod97_valid(stripped), .None
	case "verhoeff":
		return verhoeff_valid(stripped), .None
	case "ean13":
		return ean13_valid(stripped), .None
	}
	return false, .None
}

verify_text_checksum :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}

// From the right, double every second digit (subtracting 9 when the
// doubled value exceeds 9), then sum every digit; valid when the sum is a
// multiple of 10. Any non-digit character answers false.
@(private = "file")
luhn_valid :: proc(digits: string) -> bool {
	sum := 0
	for i := 0; i < len(digits); i += 1 {
		c := digits[len(digits) - 1 - i]
		if c < '0' || c > '9' {
			return false
		}
		digit := int(c - '0')
		if i % 2 == 1 {
			digit *= 2
			if digit > 9 {
				digit -= 9
			}
		}
		sum += digit
	}
	return sum % 10 == 0
}

// The ISBN-10 convention: exactly 10 characters, positions weighted 10..1
// left to right, with the final character allowed to be X/x meaning 10.
// Any other non-digit character, or an X anywhere but the last position,
// answers false.
@(private = "file")
mod11_valid :: proc(value: string) -> bool {
	if len(value) != 10 {
		return false
	}
	sum := 0
	for i := 0; i < len(value); i += 1 {
		c := value[i]
		weight := 10 - i
		digit: int
		switch {
		case c == 'X' || c == 'x':
			if i != len(value) - 1 {
				return false
			}
			digit = 10
		case c >= '0' && c <= '9':
			digit = int(c - '0')
		case:
			return false
		}
		sum += weight * digit
	}
	return sum % 11 == 0
}

// ISO 7064 / IBAN: the first four characters move to the end, letters
// A-Z (case-insensitive) map to 10-35 and digits stay as themselves; the
// remainder folds in incrementally, one decimal digit of the expanded
// string at a time. Valid when the final remainder is 1. Any character
// that is neither a letter nor a digit answers false.
@(private = "file")
mod97_valid :: proc(value: string) -> bool {
	if len(value) < 4 {
		return false
	}
	rearranged := strings.concatenate({value[4:], value[:4]}, context.temp_allocator)
	remainder := 0
	for i := 0; i < len(rearranged); i += 1 {
		c := rearranged[i]
		switch {
		case c >= '0' && c <= '9':
			remainder = (remainder * 10 + int(c - '0')) % 97
		case c >= 'A' && c <= 'Z':
			letter_value := int(c - 'A') + 10
			remainder = (remainder*10 + letter_value/10) % 97
			remainder = (remainder*10 + letter_value%10) % 97
		case c >= 'a' && c <= 'z':
			letter_value := int(c - 'a') + 10
			remainder = (remainder*10 + letter_value/10) % 97
			remainder = (remainder*10 + letter_value%10) % 97
		case:
			return false
		}
	}
	return remainder == 1
}

// The standard Verhoeff multiplication (d), permutation (p), and inverse
// (inv) tables.
@(private = "file")
VERHOEFF_D := [10][10]int {
	{0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
	{1, 2, 3, 4, 0, 6, 7, 8, 9, 5},
	{2, 3, 4, 0, 1, 7, 8, 9, 5, 6},
	{3, 4, 0, 1, 2, 8, 9, 5, 6, 7},
	{4, 0, 1, 2, 3, 9, 5, 6, 7, 8},
	{5, 9, 8, 7, 6, 0, 4, 3, 2, 1},
	{6, 5, 9, 8, 7, 1, 0, 4, 3, 2},
	{7, 6, 5, 9, 8, 2, 1, 0, 4, 3},
	{8, 7, 6, 5, 9, 3, 2, 1, 0, 4},
	{9, 8, 7, 6, 5, 4, 3, 2, 1, 0},
}

@(private = "file")
VERHOEFF_P := [8][10]int {
	{0, 1, 2, 3, 4, 5, 6, 7, 8, 9},
	{1, 5, 7, 6, 2, 8, 3, 0, 9, 4},
	{5, 8, 0, 3, 7, 9, 6, 1, 4, 2},
	{8, 9, 1, 6, 0, 4, 3, 5, 2, 7},
	{9, 4, 5, 3, 1, 2, 6, 8, 7, 0},
	{4, 2, 8, 6, 5, 7, 3, 9, 0, 1},
	{2, 7, 9, 3, 8, 0, 6, 4, 1, 5},
	{7, 0, 4, 6, 9, 1, 3, 2, 5, 8},
}

@(private = "file")
VERHOEFF_INV := [10]int{0, 4, 3, 2, 1, 5, 6, 7, 8, 9}

// EAN-13 / ISBN-13: exactly 13 digits, weighted 1,3,1,3,... from the left
// over the first 12; valid when the weighted sum plus the 13th digit is a
// multiple of 10. Any non-digit character, or a length other than 13,
// answers false.
@(private = "file")
ean13_valid :: proc(digits: string) -> bool {
	if len(digits) != 13 {
		return false
	}
	sum := 0
	for i := 0; i < 13; i += 1 {
		c := digits[i]
		if c < '0' || c > '9' {
			return false
		}
		digit := int(c - '0')
		weight := i % 2 == 0 ? 1 : 3
		sum += digit * weight
	}
	return sum % 10 == 0
}

// Folds the d/p tables over the digits from the right; valid when the
// final checksum is 0. Any non-digit character answers false.
@(private = "file")
verhoeff_valid :: proc(digits: string) -> bool {
	checksum := 0
	for i := 0; i < len(digits); i += 1 {
		c := digits[len(digits) - 1 - i]
		if c < '0' || c > '9' {
			return false
		}
		digit := int(c - '0')
		checksum = VERHOEFF_D[checksum][VERHOEFF_P[i % 8][digit]]
	}
	return checksum == 0
}
