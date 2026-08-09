package value

// toggle — value: true|false — a literal toggle. node.a holds it as 0 or 1.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_toggle := schema.Schema {
	id          = .Toggle,
	name        = "toggle",
	description = "A literal toggle value.",
	input       = {{name = "value", description = "The toggle itself.", shape = .Toggle_Literal}},
	output      = {kind = .Toggle},
	validate    = validate_value_toggle,
	compile     = compile_value_toggle,
	typecheck   = typecheck_value_toggle,
	resolve     = resolve_value_toggle,
	verify      = verify_value_toggle,
	pure        = true,
	layout      = .Leaf,
}

validate_value_toggle :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_toggle)
	return {type = {kind = .Toggle}}
}

compile_value_toggle :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value: u32 = schema.toggle_of(object, "value") ? 1 : 0
	return schema.push(builder, {kind = schema_value_toggle.id, a = value})
}

typecheck_value_toggle :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a > 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return node.a != 0, .None
}

verify_value_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
