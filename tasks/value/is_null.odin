package value

// is_null — value: any task — outputs a toggle: whether the value is null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_is_null := schema.Schema {
	id          = .Is_Null,
	name        = "value.is_null",
	description = "Whether the value is null.",
	input       = {{name = "value", description = "The value to examine.", shape = .Task, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_value_is_null,
	compile     = compile_value_is_null,
	typecheck   = typecheck_value_is_null,
	resolve     = resolve_value_is_null,
	verify      = verify_value_is_null,
	pure        = true,
}

validate_value_is_null :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_is_null)
	return {type = {kind = .Toggle}}
}

compile_value_is_null :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_value_is_null.id, engine.node_operand(value))
}

typecheck_value_is_null :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	return value == nil, .None
}

verify_value_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
