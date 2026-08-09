package value

// is_any — value: any task — outputs a toggle: whether the value exists at all; always true.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_is_any := schema.Schema {
	id          = .Is_Any,
	name        = "value.is_any",
	description = "Whether the value exists at all; always true.",
	input       = {{name = "value", description = "The value to examine.", shape = .Task, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_value_is_any,
	compile     = compile_value_is_any,
	typecheck   = typecheck_value_is_any,
	resolve     = resolve_value_is_any,
	verify      = verify_value_is_any,
	pure        = true,
}

validate_value_is_any :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_is_any)
	return {type = {kind = .Toggle}}
}

compile_value_is_any :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_value_is_any.id, engine.node_operand(value))
}

typecheck_value_is_any :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_is_any :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	_ = value
	return true, .None
}

verify_value_is_any :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
