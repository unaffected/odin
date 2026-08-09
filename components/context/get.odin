package run_context

// context_get — key: text component, fallback?: any component — reads the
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
		{name = "key", description = "The key to read.", shape = .Component, produces = {kind = .Text}},
		{name = "fallback", description = "Resolved when the key is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_context_get,
	compile     = compile_context_get,
	typecheck   = typecheck_context_get,
	resolve     = resolve_context_get,
	verify      = verify_context_get,
	pure        = false,
}

validate_context_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_context_get)
	return {type = {kind = .Any}}
}

compile_context_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	key := schema.field(builder, object, "key")
	if fallback, present := schema.optional_field(builder, object, "fallback"); present {
		return schema.push(builder, schema_context_get.id, engine.node_operand(key), engine.node_operand(fallback))
	}
	return schema.push(builder, schema_context_get.id, engine.node_operand(key))
}

typecheck_context_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand_with_optional(program, node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_context_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	key := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if strings.has_prefix(key, engine.RESERVED_PREFIX) {
		if value, found := engine.lookup_callback(running_engine, key); found {
			return value, .None
		}
		return resolve_context_missing(running_engine, operands)
	}
	if running_engine.run_context == nil {
		return nil, .Missing_Context
	}
	if value, present := running_engine.run_context.entries[key]; present {
		return value, .None
	}
	return resolve_context_missing(running_engine, operands)
}

// Shared by the reading context components: a miss resolves the fallback
// (the second operand), or null when the schema gave none.
resolve_context_missing :: proc(running_engine: ^engine.Engine, operands: []u32) -> (result: engine.Value, error: engine.Run_Error) {
	if len(operands) < 2 {
		return nil, .None
	}
	return engine.resolve_operand(running_engine, operands[1])
}

verify_context_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
