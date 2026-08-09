package literal

// boolean — value: true|false — a literal boolean. node.a holds it as 0 or 1.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_boolean := schema.Schema {
	id          = .Boolean,
	name        = "boolean",
	description = "A literal boolean value.",
	input       = {{name = "value", description = "The boolean itself.", shape = .Boolean_Literal}},
	output      = {kind = .Boolean},
	validate    = validate_literal_boolean,
	compile     = compile_literal_boolean,
	typecheck   = typecheck_literal_boolean,
	resolve     = resolve_literal_boolean,
	verify      = verify_literal_boolean,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_boolean :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_literal_boolean)
	return {type = {kind = .Boolean}}
}

compile_literal_boolean :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value: u32 = schema.boolean_of(object, "value") ? 1 : 0
	return schema.push(builder, {kind = schema_literal_boolean.id, a = value})
}

typecheck_literal_boolean :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a > 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .Boolean}
	return .None
}

resolve_literal_boolean :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return node.a != 0, .None
}

verify_literal_boolean :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
