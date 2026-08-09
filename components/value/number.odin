package value

// number — value: number — a literal number. node.value holds it.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_number := schema.Schema {
	id          = .Number,
	name        = "number",
	description = "A literal number value.",
	input       = {{name = "value", description = "The number itself.", shape = .Number_Literal}},
	output      = {kind = .Number},
	validate    = validate_value_number,
	compile     = compile_value_number,
	typecheck   = typecheck_value_number,
	resolve     = resolve_value_number,
	verify      = verify_value_number,
	pure        = true,
	layout      = .Leaf,
}

validate_value_number :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_number)
	return {type = {kind = .Number}}
}

compile_value_number :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, {kind = schema_value_number.id, value = schema.number_of(object, "value")})
}

typecheck_value_number :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	types[index] = {kind = .Number}
	return .None
}

resolve_value_number :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return node.value, .None
}

verify_value_number :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
