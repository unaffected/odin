package run_context

// context_get — key: string component, fallback?: any component — reads the
// value stored under key in the run context. "$callback..." keys read the
// engine's callback frame stack instead of the map. A missing key resolves
// the fallback, or null without one. node.a = key, node.b = fallback.
//
// (The package is run_context because context is an Odin keyword; the
// directory and the schema names keep the concept's name.)

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_context_get := schema.Schema {
	id          = .Context_Get,
	name        = "context_get",
	description = "Reads the value stored under a key in the run context.",
	input       = {
		{name = "key", description = "The key to read.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the key is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_context_get,
	compile     = compile_context_get,
	typecheck   = typecheck_context_get,
	resolve     = resolve_context_get,
	verify      = verify_context_get,
	pure        = false,
	layout      = .One_Optional,
}

validate_context_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_context_get)
	return {type = {kind = .Any}}
}

compile_context_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	key := schema.field(builder, object, "key")
	fallback := schema.optional_field(builder, object, "fallback")
	return schema.push(builder, {kind = schema_context_get.id, a = key, b = fallback})
}

typecheck_context_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand_with_optional(node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_context_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	key := engine.resolve_string_operand(running_engine, node.a) or_return
	if strings.has_prefix(key, engine.RESERVED_PREFIX) {
		if value, found := engine.lookup_callback(running_engine, key); found {
			return value, .None
		}
		return resolve_context_missing(running_engine, node.b)
	}
	if running_engine.run_context == nil {
		return nil, .Missing_Context
	}
	if value, present := running_engine.run_context.entries[key]; present {
		return value, .None
	}
	return resolve_context_missing(running_engine, node.b)
}

// Shared by the reading context components: a miss resolves the fallback
// node, or null when the schema gave none.
resolve_context_missing :: proc(running_engine: ^engine.Engine, fallback: u32) -> (result: engine.Value, error: engine.Run_Error) {
	if fallback == engine.NIL_INDEX {
		return nil, .None
	}
	return engine.resolve(running_engine, fallback)
}

verify_context_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
