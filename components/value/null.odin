package value

// null — {} — the literal null value.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_null := schema.Schema {
	id          = .Null,
	name        = "null",
	description = "The literal null value.",
	output      = {kind = .Null},
	validate    = validate_value_null,
	compile     = compile_value_null,
	typecheck   = typecheck_value_null,
	resolve     = resolve_value_null,
	verify      = verify_value_null,
	pure        = true,
	layout      = .Leaf,
}

validate_value_null :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_null)
	return {type = {kind = .Null}}
}

compile_value_null :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, {kind = schema_value_null.id})
}

typecheck_value_null :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_value_null :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return nil, .None
}

verify_value_null :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
