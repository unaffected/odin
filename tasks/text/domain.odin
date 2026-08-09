package text

// domain — value: text task — outputs a toggle: whether the text has
// domain-name label shape (each dot-separated label 1-63 alphanumerics
// with optional interior hyphens) and is at most 253 characters overall.
// The two checks are independent kernel primitives (a regex can't easily
// count total length across labels), so this is a composite:
// logic.all(text.matches(v, label pattern), guard.less_or_equal(text.length(v), 253)).

import "core:encoding/json"

import "../../schema"
import "../../engine"

DOMAIN_LABEL_PATTERN :: `^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$`
DOMAIN_MAX_LENGTH :: 253

schema_text_domain := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.domain",
	description = "Whether the text is a valid domain name (label shape and a 253-character length limit).",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_domain,
	compile     = compile_text_domain,
}

validate_text_domain :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_domain)
	return {type = {kind = .Toggle}}
}

compile_text_domain :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, DOMAIN_LABEL_PATTERN)))
	length := schema.push(builder, .Length, engine.node_operand(value))
	limit := schema.push(builder, .Number, schema.number_operand(builder, DOMAIN_MAX_LENGTH))
	within_limit := schema.push(builder, .Less_Or_Equal, engine.node_operand(length), engine.node_operand(limit))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(within_limit))
}
