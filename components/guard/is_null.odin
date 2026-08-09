package guard

// is_null — value: any component — outputs a boolean: whether the value is null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_null := schema.Schema {
	id          = .Is_Null,
	name        = "is_null",
	description = "Whether the value is null.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_null,
	compile     = compile_guard_is_null,
	typecheck   = typecheck_guard_is_null,
	resolve     = resolve_guard_is_null,
	verify      = verify_guard_is_null,
	pure        = true,
	layout      = .One,
}

validate_guard_is_null :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_null)
	return {type = {kind = .Boolean}}
}

compile_guard_is_null :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_is_null.id, a = value})
}

typecheck_guard_is_null :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve(running_engine, node.a) or_return
	return value == nil, .None
}

verify_guard_is_null :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
