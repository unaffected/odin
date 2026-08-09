package guard

// is_null — value: any component — outputs a toggle: whether the value is null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_null := schema.Schema {
	id          = .Is_Null,
	name        = "is_null",
	description = "Whether the value is null.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_guard_is_null,
	compile     = compile_guard_is_null,
	typecheck   = typecheck_guard_is_null,
	resolve     = resolve_guard_is_null,
	verify      = verify_guard_is_null,
	pure        = true,
}

validate_guard_is_null :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_null)
	return {type = {kind = .Toggle}}
}

compile_guard_is_null :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_guard_is_null.id, engine.node_operand(value))
}

typecheck_guard_is_null :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	return value == nil, .None
}

verify_guard_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
