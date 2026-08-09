package guard

// is_toggle — value: any component — outputs a toggle: whether the value is a boolean.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_toggle := schema.Schema {
	id          = .Is_Toggle,
	name        = "is_toggle",
	description = "Whether the value is a toggle.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_guard_is_toggle,
	compile     = compile_guard_is_toggle,
	typecheck   = typecheck_guard_is_toggle,
	resolve     = resolve_guard_is_toggle,
	verify      = verify_guard_is_toggle,
	pure        = true,
	layout      = .One,
}

validate_guard_is_toggle :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_toggle)
	return {type = {kind = .Toggle}}
}

compile_guard_is_toggle :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_is_toggle.id, a = value})
}

typecheck_guard_is_toggle :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_is_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve(running_engine, node.a) or_return
	_, is_toggle_value := value.(bool)
	return is_toggle_value, .None
}

verify_guard_is_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
