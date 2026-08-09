package literal

// null — {} — the literal null value.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_null := schema.Schema {
	id          = .Null,
	name        = "null",
	description = "The literal null value.",
	output      = {kind = .Null},
	validate    = validate_literal_null,
	compile     = compile_literal_null,
	typecheck   = typecheck_literal_null,
	resolve     = resolve_literal_null,
	verify      = verify_literal_null,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_null :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_literal_null)
	return {type = {kind = .Null}}
}

compile_literal_null :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, {kind = schema_literal_null.id})
}

typecheck_literal_null :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_literal_null :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return nil, .None
}

verify_literal_null :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
