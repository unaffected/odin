package text

// not_blank — value: text task — outputs a toggle: whether the text has
// at least one non-whitespace character. A composite: it compiles to
// logic.none([text.matches(value, "^[ \t\r\n]*$")]) — the opposite of "is
// entirely whitespace (or empty)" — and does not exist at run time.

import "core:encoding/json"

import "../../schema"
import "../../engine"

NOT_BLANK_PATTERN :: `^[ \t\r\n]*$`

schema_text_not_blank := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.not_blank",
	description = "Whether the text has at least one non-whitespace character.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_not_blank,
	compile     = compile_text_not_blank,
}

validate_text_not_blank :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_not_blank)
	return {type = {kind = .Toggle}}
}

compile_text_not_blank :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	blank := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, NOT_BLANK_PATTERN)))
	return schema.push(builder, .None, engine.node_operand(blank))
}
