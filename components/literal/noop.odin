package literal

// noop — {} — does nothing, outputs null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_noop := schema.Schema {
	id          = .Noop,
	name        = "noop",
	description = "Does nothing and outputs null.",
	output      = {kind = .Null},
	validate    = validate_literal_noop,
	compile     = compile_literal_noop,
	typecheck   = typecheck_literal_noop,
	resolve     = resolve_literal_noop,
	verify      = verify_literal_noop,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_noop :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_literal_noop)
	return {type = {kind = .Null}}
}

compile_literal_noop :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, {kind = schema_literal_noop.id})
}

typecheck_literal_noop :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_literal_noop :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return nil, .None
}

verify_literal_noop :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
