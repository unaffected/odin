package value

// noop — {} — does nothing, outputs null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_noop := schema.Schema {
	id          = .Noop,
	name        = "noop",
	description = "Does nothing and outputs null.",
	output      = {kind = .Null},
	validate    = validate_value_noop,
	compile     = compile_value_noop,
	typecheck   = typecheck_value_noop,
	resolve     = resolve_value_noop,
	verify      = verify_value_noop,
	pure        = true,
	layout      = .Leaf,
}

validate_value_noop :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_noop)
	return {type = {kind = .Null}}
}

compile_value_noop :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, {kind = schema_value_noop.id})
}

typecheck_value_noop :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_value_noop :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	return nil, .None
}

verify_value_noop :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
