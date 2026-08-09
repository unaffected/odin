package text

// trimmed — value: text task — outputs a toggle: whether the text has no
// leading or trailing whitespace and is non-empty.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_text_trimmed := schema.Schema {
	id          = .Trimmed,
	name        = "text.trimmed",
	description = "Whether the text has no leading or trailing whitespace and is non-empty.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_trimmed,
	compile     = compile_text_trimmed,
	typecheck   = typecheck_text_trimmed,
	resolve     = resolve_text_trimmed,
	verify      = verify_text_trimmed,
	pure        = true,
}

validate_text_trimmed :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_trimmed)
	return {type = {kind = .Toggle}}
}

compile_text_trimmed :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_text_trimmed.id, engine.node_operand(value))
}

typecheck_text_trimmed :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_text_trimmed :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if value == "" {
		return false, .None
	}
	return strings.trim_space(value) == value, .None
}

verify_text_trimmed :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
