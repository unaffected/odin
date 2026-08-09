package guard

// is_any — value: any component — outputs a boolean: whether the value exists at all; always true.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_any := schema.Schema {
	id          = .Is_Any,
	name        = "is_any",
	description = "Whether the value exists at all; always true.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_any,
	compile     = compile_guard_is_any,
	typecheck   = typecheck_guard_is_any,
	resolve     = resolve_guard_is_any,
	verify      = verify_guard_is_any,
	pure        = true,
	layout      = .One,
}

validate_guard_is_any :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_any)
	return {type = {kind = .Boolean}}
}

compile_guard_is_any :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_is_any.id, a = value})
}

typecheck_guard_is_any :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_any :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve(running_engine, node.a) or_return
	_ = value
	return true, .None
}

verify_guard_is_any :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
