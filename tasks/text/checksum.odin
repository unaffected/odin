package text

// checksum — value: text, algorithm: choice — outputs a toggle: whether the
// text (spaces, hyphens, dots, and slashes stripped) satisfies the named
// checksum algorithm. An empty or otherwise-invalid remainder answers
// false; this task never runs an error, it only ever answers true or
// false.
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
//
// The six national document-number algorithms below (Task 15b) all strip
// to digits only and reject a stripped value of the wrong length before
// weighing anything; wrong length answers false, never an error.
//
// cpf (Brazilian): 11 digits, all-same-digit rejected. Check digit 1 is
// the weighted sum of the first 9 digits with weights 10..2, remainder r
// = sum%11, digit = (r<2) ? 0 : 11-r. Check digit 2 is the same rule over
// the first 10 digits (the 9 plus check digit 1) with weights 11..2.
//
// cnpj (Brazilian): 14 digits, all-same-digit rejected. Check digit 1 is
// the weighted sum of the first 12 digits with weights
// [5,4,3,2,9,8,7,6,5,4,3,2], same r<2→0/11-r rule. Check digit 2 is the
// same rule over the first 13 digits with weights
// [6,5,4,3,2,9,8,7,6,5,4,3,2].
//
// bsn (Dutch): 9 digits, all-zero rejected. Weights 9,8,7,6,5,4,3,2 over
// the first eight digits plus -1 for the ninth; valid when the weighted
// sum is a multiple of 11.
//
// pesel (Polish): 11 digits. Weights 1,3,7,9,1,3,7,9,1,3 over the first
// ten digits; the check digit (the 11th) must equal (10 - (sum%10)) % 10.
//
// nip (Polish): 10 digits. Weights 6,5,7,2,3,4,5,6,7 over the first nine
// digits; the check digit (the 10th) must equal sum%11 — a computed
// checksum of 10 has no valid check digit, so it answers false.
//
// nif (Portuguese): 9 digits. Weights 9..2 over the first eight digits;
// remainder r = sum%11; the check digit (the 9th) must equal (r<2) ? 0 :
// 11-r.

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
CHECKSUM_CHOICES := []string{"luhn", "mod11", "mod97", "verhoeff", "ean13", "cpf", "cnpj", "bsn", "pesel", "nip", "nif"}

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
	description = "Whether the text (spaces, hyphens, dots, and slashes stripped) satisfies the named checksum algorithm.",
	input       = {
		{name = "value", description = "The text to check.", shape = .Task, produces = {kind = .Text}},
		// Keep in sync with CHECKSUM_CHOICES above (same names, same order —
		// choice index becomes the immediate operand compile/typecheck/
		// resolve decode against CHECKSUM_CHOICES).
		{
			name = "algorithm",
			description = "The checksum algorithm to check against.",
			shape = .Choice,
			choices = {"luhn", "mod11", "mod97", "verhoeff", "ean13", "cpf", "cnpj", "bsn", "pesel", "nip", "nif"},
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

	// Spaces, hyphens, dots, and slashes are all punctuation that grouped
	// national document numbers use (CPF "123.456.789-00", CNPJ
	// "12.345.678/0001-90") — stripped uniformly across every algorithm
	// rather than only for the six document-number ones added in Task
	// 15b. The original four algorithms (luhn, mod11, mod97, verhoeff)
	// and ean13 never legitimately contain a dot or slash in their own
	// canonical forms, so widening the strip set costs them nothing and
	// keeps this one loop simple instead of branching per algorithm.
	builder := strings.builder_make(context.temp_allocator)
	for r in value {
		if r == ' ' || r == '-' || r == '.' || r == '/' {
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
	case "cpf":
		return cpf_valid(stripped), .None
	case "cnpj":
		return cnpj_valid(stripped), .None
	case "bsn":
		return bsn_valid(stripped), .None
	case "pesel":
		return pesel_valid(stripped), .None
	case "nip":
		return nip_valid(stripped), .None
	case "nif":
		return nif_valid(stripped), .None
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

// Verhoeff's third table, the multiplicative inverse permutation, is
// deliberately absent: it is needed only to GENERATE a check digit, and
// the platform validates numbers it is given, never mints them. Verifying
// is the whole loop below — fold the digits through VERHOEFF_D and
// VERHOEFF_P and require zero. Add the inverse table back the day a
// check-digit-generating task lands, not before.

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

// Parses `digits` into `out` (already sized to the exact expected length
// by every caller below) as base-10 digits. Answers false — leaving `out`
// partially written, which every caller discards on a false result —
// when the length doesn't match or any character isn't a decimal digit.
@(private = "file")
parse_digits :: proc(digits: string, out: []int) -> bool {
	if len(digits) != len(out) {
		return false
	}
	for i := 0; i < len(digits); i += 1 {
		c := digits[i]
		if c < '0' || c > '9' {
			return false
		}
		out[i] = int(c - '0')
	}
	return true
}

// True when every entry in `values` is the same digit (all-same-digit
// numbers are common placeholder/fraud values that CPF and CNPJ both
// explicitly reject even though they'd otherwise pass the weighted
// checksum for a handful of digits).
@(private = "file")
all_same_digit :: proc(values: []int) -> bool {
	for value in values[1:] {
		if value != values[0] {
			return false
		}
	}
	return true
}

// The r<2 → 0, else 11-r check-digit rule shared by cpf, cnpj, and nif.
@(private = "file")
mod11_check_digit :: proc(sum: int) -> int {
	r := sum % 11
	if r < 2 {
		return 0
	}
	return 11 - r
}

// cpf (Brazilian CPF): 11 digits, all-same-digit rejected. Check digit 1
// weighs the first 9 digits 10..2; check digit 2 weighs the first 10
// (the 9 plus check digit 1) 11..2. Both use mod11_check_digit.
@(private = "file")
cpf_valid :: proc(digits: string) -> bool {
	values: [11]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	if all_same_digit(values[:]) {
		return false
	}
	sum1 := 0
	for i := 0; i < 9; i += 1 {
		sum1 += values[i] * (10 - i)
	}
	check1 := mod11_check_digit(sum1)
	if values[9] != check1 {
		return false
	}
	sum2 := 0
	for i := 0; i < 10; i += 1 {
		sum2 += values[i] * (11 - i)
	}
	check2 := mod11_check_digit(sum2)
	return values[10] == check2
}

@(private = "file")
CNPJ_WEIGHTS_1 := [12]int{5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2}
@(private = "file")
CNPJ_WEIGHTS_2 := [13]int{6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2}

// cnpj (Brazilian CNPJ): 14 digits, all-same-digit rejected. Check digit
// 1 weighs the first 12 digits with CNPJ_WEIGHTS_1; check digit 2 weighs
// the first 13 (the 12 plus check digit 1) with CNPJ_WEIGHTS_2. Both use
// mod11_check_digit.
@(private = "file")
cnpj_valid :: proc(digits: string) -> bool {
	values: [14]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	if all_same_digit(values[:]) {
		return false
	}
	sum1 := 0
	for i := 0; i < 12; i += 1 {
		sum1 += values[i] * CNPJ_WEIGHTS_1[i]
	}
	check1 := mod11_check_digit(sum1)
	if values[12] != check1 {
		return false
	}
	sum2 := 0
	for i := 0; i < 13; i += 1 {
		sum2 += values[i] * CNPJ_WEIGHTS_2[i]
	}
	check2 := mod11_check_digit(sum2)
	return values[13] == check2
}

@(private = "file")
BSN_WEIGHTS := [9]int{9, 8, 7, 6, 5, 4, 3, 2, -1}

// bsn (Dutch BSN): 9 digits, all-zero rejected. Weights 9..2 over the
// first eight digits plus -1 for the ninth; valid when the weighted sum
// is a multiple of 11.
@(private = "file")
bsn_valid :: proc(digits: string) -> bool {
	values: [9]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	all_zero := true
	for value in values {
		if value != 0 {
			all_zero = false
			break
		}
	}
	if all_zero {
		return false
	}
	sum := 0
	for i := 0; i < 9; i += 1 {
		sum += values[i] * BSN_WEIGHTS[i]
	}
	return sum % 11 == 0
}

@(private = "file")
PESEL_WEIGHTS := [10]int{1, 3, 7, 9, 1, 3, 7, 9, 1, 3}

// pesel (Polish PESEL): 11 digits. Weights 1,3,7,9,1,3,7,9,1,3 over the
// first ten digits; the 11th must equal (10 - (sum%10)) % 10.
@(private = "file")
pesel_valid :: proc(digits: string) -> bool {
	values: [11]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	sum := 0
	for i := 0; i < 10; i += 1 {
		sum += values[i] * PESEL_WEIGHTS[i]
	}
	check := (10 - (sum % 10)) % 10
	return values[10] == check
}

@(private = "file")
NIP_WEIGHTS := [9]int{6, 5, 7, 2, 3, 4, 5, 6, 7}

// nip (Polish NIP): 10 digits. Weights 6,5,7,2,3,4,5,6,7 over the first
// nine digits; the 10th must equal sum%11 — a computed checksum of 10 has
// no valid check digit, so it answers false.
@(private = "file")
nip_valid :: proc(digits: string) -> bool {
	values: [10]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	sum := 0
	for i := 0; i < 9; i += 1 {
		sum += values[i] * NIP_WEIGHTS[i]
	}
	check := sum % 11
	if check == 10 {
		return false
	}
	return values[9] == check
}

// nif (Portuguese NIF): 9 digits. Weights 9..2 over the first eight
// digits; the 9th must equal mod11_check_digit(sum).
@(private = "file")
nif_valid :: proc(digits: string) -> bool {
	values: [9]int
	if !parse_digits(digits, values[:]) {
		return false
	}
	sum := 0
	for i := 0; i < 8; i += 1 {
		sum += values[i] * (9 - i)
	}
	check := mod11_check_digit(sum)
	return values[8] == check
}
