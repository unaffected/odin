package text

// imei — value: text task — outputs a toggle: is the text 15 digits AND
// does it pass the Luhn checksum? A composite:
// logic.all(text.matches(v, "^[0-9]{15}$"), text.checksum(v, "luhn")).

import "core:encoding/json"

import "../../schema"
import "../../engine"

IMEI_PATTERN :: `^[0-9]{15}$`

schema_text_imei := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.imei",
	description = "Whether the text is a valid IMEI (15 digits plus Luhn checksum).",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_imei,
	compile     = compile_text_imei,
}

validate_text_imei :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_imei)
	return {type = {kind = .Toggle}}
}

compile_text_imei :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IMEI_PATTERN)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index("luhn")))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}
