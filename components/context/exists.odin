package run_context

// context_exists — key: text component — outputs whether the key is
// present: in the callback frame stack for "$callback..." keys, in the run
// context otherwise. node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_context_exists := schema.Schema {
	id          = .Context_Exists,
	name        = "context_exists",
	description = "Outputs whether a key is present in the run context.",
	input       = {{name = "key", description = "The key to look for.", shape = .Component, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_context_exists,
	compile     = compile_context_exists,
	typecheck   = typecheck_context_exists,
	resolve     = resolve_context_exists,
	verify      = verify_context_exists,
	pure        = false,
}

validate_context_exists :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_context_exists)
	return {type = {kind = .Toggle}}
}

compile_context_exists :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	key := schema.field(builder, object, "key")
	return schema.push(builder, schema_context_exists.id, engine.node_operand(key))
}

typecheck_context_exists :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_context_exists :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	key := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if strings.has_prefix(key, engine.RESERVED_PREFIX) {
		_, found := engine.lookup_callback(running_engine, key)
		return found, .None
	}
	if running_engine.run_context == nil {
		return nil, .Missing_Context
	}
	_, present := running_engine.run_context.entries[key]
	return present, .None
}

verify_context_exists :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
