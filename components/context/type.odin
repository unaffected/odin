package run_context

// context_type — key: text component — outputs the stored value's type as
// text: "missing", "null", "toggle", "number", "text", "list", or
// "dictionary". The safe companion to context_get when null is ambiguous.
// node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_context_type := schema.Schema {
	id          = .Context_Type,
	name        = "context_type",
	description = "Outputs the type name of the value stored under a key.",
	input       = {{name = "key", description = "The key to examine.", shape = .Component, produces = {kind = .Text}}},
	output      = {kind = .Text},
	validate    = validate_context_type,
	compile     = compile_context_type,
	typecheck   = typecheck_context_type,
	resolve     = resolve_context_type,
	verify      = verify_context_type,
	pure        = false,
}

validate_context_type :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_context_type)
	return {type = {kind = .Text}}
}

compile_context_type :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	key := schema.field(builder, object, "key")
	return schema.push(builder, schema_context_type.id, engine.node_operand(key))
}

typecheck_context_type :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Text}
	return .None
}

resolve_context_type :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	key := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if strings.has_prefix(key, engine.RESERVED_PREFIX) {
		value, found := engine.lookup_callback(running_engine, key)
		if !found {
			return "missing", .None
		}
		return engine.type_name_of(value), .None
	}
	if running_engine.run_context == nil {
		return nil, .Missing_Context
	}
	value, present := running_engine.run_context.entries[key]
	if !present {
		return "missing", .None
	}
	return engine.type_name_of(value), .None
}

verify_context_type :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Text)
}
