package text

// postal_code — value: text task, country: choice[...] (required, no
// default — a postal code's shape only makes sense for a named country) —
// outputs a toggle: does the text match that country's postal-code shape?
// A composite: compile switches on the authored country choice and emits
// exactly one text.matches node for that country's pattern.

import "core:encoding/json"

import "../../schema"
import "../../engine"

POSTAL_CODE_US_PATTERN :: `^[0-9]{5}(-[0-9]{4})?$`
POSTAL_CODE_GB_PATTERN :: `^[A-Za-z]{1,2}[0-9][A-Za-z0-9]? [0-9][A-Za-z]{2}$`
POSTAL_CODE_DE_PATTERN :: `^[0-9]{5}$`
POSTAL_CODE_FR_PATTERN :: `^[0-9]{5}$`
POSTAL_CODE_BR_PATTERN :: `^[0-9]{5}-?[0-9]{3}$`
POSTAL_CODE_NL_PATTERN :: `^[0-9]{4} ?[A-Za-z]{2}$`
POSTAL_CODE_PL_PATTERN :: `^[0-9]{2}-[0-9]{3}$`
POSTAL_CODE_PT_PATTERN :: `^[0-9]{4}-[0-9]{3}$`
POSTAL_CODE_CA_PATTERN :: `^[A-Za-z][0-9][A-Za-z] ?[0-9][A-Za-z][0-9]$`
POSTAL_CODE_JP_PATTERN :: `^[0-9]{3}-?[0-9]{4}$`

POSTAL_CODE_COUNTRIES := []string{"US", "GB", "DE", "FR", "BR", "NL", "PL", "PT", "CA", "JP"}

schema_text_postal_code := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.postal_code",
	description = "Whether the text is a valid postal code for the given country.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		{
			name = "country",
			description = "The ISO 3166-1 alpha-2 country whose postal-code shape to check against.",
			shape = .Choice,
			choices = {"US", "GB", "DE", "FR", "BR", "NL", "PL", "PT", "CA", "JP"},
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_postal_code,
	compile     = compile_text_postal_code,
}

validate_text_postal_code :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_postal_code)
	return {type = {kind = .Toggle}}
}

@(private = "file")
postal_code_pattern :: proc(country: string) -> string {
	switch country {
	case "US":
		return POSTAL_CODE_US_PATTERN
	case "GB":
		return POSTAL_CODE_GB_PATTERN
	case "DE":
		return POSTAL_CODE_DE_PATTERN
	case "FR":
		return POSTAL_CODE_FR_PATTERN
	case "BR":
		return POSTAL_CODE_BR_PATTERN
	case "NL":
		return POSTAL_CODE_NL_PATTERN
	case "PL":
		return POSTAL_CODE_PL_PATTERN
	case "PT":
		return POSTAL_CODE_PT_PATTERN
	case "CA":
		return POSTAL_CODE_CA_PATTERN
	case "JP":
		return POSTAL_CODE_JP_PATTERN
	}
	return POSTAL_CODE_US_PATTERN
}

compile_text_postal_code :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	country := schema.text_of(object, "country")
	pattern := postal_code_pattern(country)
	return schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, pattern)))
}
