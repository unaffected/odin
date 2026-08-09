package literal

// string — value: string — a literal string. node.a is its index in the
// string table.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_string := schema.Schema {
	id          = .String,
	name        = "string",
	description = "A literal string value.",
	input       = {{name = "value", description = "The string itself.", shape = .String_Literal}},
	output      = {kind = .String},
	validate    = validate_literal_string,
	compile     = compile_literal_string,
	typecheck   = typecheck_literal_string,
	resolve     = resolve_literal_string,
	verify      = verify_literal_string,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_string :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_literal_string)
	return {type = {kind = .String}}
}

compile_literal_string :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.string_of(object, "value")
	return schema.push(builder, {kind = schema_literal_string.id, a = schema.intern(builder, value)})
}

typecheck_literal_string :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= u32(len(program.strings)) {
		return .Invalid_String
	}
	types[index] = {kind = .String}
	return .None
}

resolve_literal_string :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	if node.a >= u32(len(running_engine.program.strings)) {
		return nil, .Invalid_Node
	}
	return running_engine.program.strings[node.a], .None
}

verify_literal_string :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .String)
}
