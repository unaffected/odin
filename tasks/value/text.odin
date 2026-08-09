package value

// text — value: text — literal text. One text-ref operand names it in the
// string table.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_text := schema.Schema {
	id          = .Text,
	name        = "value.text",
	description = "A literal text value.",
	input       = {{name = "value", description = "The text itself.", shape = .Text_Literal}},
	output      = {kind = .Text},
	validate    = validate_value_text,
	compile     = compile_value_text,
	typecheck   = typecheck_value_text,
	resolve     = resolve_value_text,
	verify      = verify_value_text,
	pure        = true,
}

validate_value_text :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_text)
	return {type = {kind = .Text}}
}

compile_value_text :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.text_of(object, "value")
	return schema.push(builder, schema_value_text.id, engine.text_operand(schema.intern(builder, value)))
}

typecheck_value_text :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 1) or_return
	_ = engine.text_ref(operands[0]) or_return
	types[index] = {kind = .Text}
	return .None
}

resolve_value_text :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	return engine.operand_text(running_engine, operands[0])
}

verify_value_text :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Text)
}
