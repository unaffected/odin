package text

// iban — value: text task — outputs a toggle: does the text have IBAN
// shape (two-letter country code, two check digits, 11-30 alphanumeric
// BBAN characters) AND pass the ISO 7064 mod-97 checksum? A composite:
// logic.all(text.matches(v, shape pattern), text.checksum(v, "mod97")).

import "core:encoding/json"

import "../../schema"
import "../../engine"

IBAN_PATTERN :: `^[A-Z]{2}[0-9]{2}[A-Za-z0-9]{11,30}$`

schema_text_iban := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.iban",
	description = "Whether the text is a valid IBAN (shape plus ISO 7064 mod-97 checksum).",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_iban,
	compile     = compile_text_iban,
}

validate_text_iban :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_iban)
	return {type = {kind = .Toggle}}
}

compile_text_iban :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IBAN_PATTERN)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index("mod97")))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}
