package guard

// is_object — value: any component — outputs a boolean: whether the value is an object.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_object := schema.Schema {
	id          = .Is_Object,
	name        = "is_object",
	description = "Whether the value is an object.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_object,
	compile     = compile_guard_is_object,
	typecheck   = typecheck_guard_is_object,
	resolve     = resolve_guard_is_object,
	verify      = verify_guard_is_object,
	pure        = true,
	layout      = .One,
}

validate_guard_is_object :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_object)
	return {type = {kind = .Boolean}}
}

compile_guard_is_object :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_is_object.id, a = value})
}

typecheck_guard_is_object :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_object :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve(running_engine, node.a) or_return
	_, is_object_value := value.(map[string]engine.Value)
	return is_object_value, .None
}

verify_guard_is_object :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
