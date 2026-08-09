package guard

// is_boolean — value: any component — outputs a boolean: whether the value is a boolean.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_boolean := schema.Schema {
	id          = .Is_Boolean,
	name        = "is_boolean",
	description = "Whether the value is a boolean.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_boolean,
	compile     = compile_guard_is_boolean,
	typecheck   = typecheck_guard_is_boolean,
	resolve     = resolve_guard_is_boolean,
	verify      = verify_guard_is_boolean,
	pure        = true,
	layout      = .One,
}

validate_guard_is_boolean :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_boolean)
	return {type = {kind = .Boolean}}
}

compile_guard_is_boolean :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_is_boolean.id, a = value})
}

typecheck_guard_is_boolean :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_boolean :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve(running_engine, node.a) or_return
	_, is_boolean_value := value.(bool)
	return is_boolean_value, .None
}

verify_guard_is_boolean :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
