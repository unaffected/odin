package run_context

// context_set — key: text component, value: any component — deep-copies
// the value into the run context under key and outputs the value, so it
// composes inside sequences. Keys in the reserved "$" namespace are
// rejected: at author time when the key is a text literal, at run time
// when it is computed. node.a = key, node.b = value.

import "core:encoding/json"
import "core:fmt"
import "core:strings"

import "../../schema"
import "../../engine"

schema_context_set := schema.Schema {
	id          = .Context_Set,
	name        = "context_set",
	description = "Stores a value in the run context and outputs it.",
	input       = {
		{name = "key", description = "The key to store under.", shape = .Component, produces = {kind = .Text}},
		{name = "value", description = "The component whose output is stored.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Any},
	validate    = validate_context_set,
	compile     = compile_context_set,
	typecheck   = typecheck_context_set,
	resolve     = resolve_context_set,
	verify      = verify_context_set,
	pure        = false,
}

validate_context_set :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_context_set)
	// A text-literal key is checked against the reserved namespace right
	// now; computed keys are checked by the engine at run time.
	if key_value, has_key := object["key"]; has_key {
		if key_object, key_is_dictionary := key_value.(json.Object); key_is_dictionary {
			if type_text, type_is_text := key_object["type"].(json.String); type_is_text && string(type_text) == "text" {
				if literal, literal_is_text := key_object["value"].(json.String); literal_is_text && strings.has_prefix(string(literal), engine.RESERVED_PREFIX) {
					schema.report_reserved_key(report, fmt.tprintf("%s.key", path), schema_context_set.name, string(literal))
				}
			}
		}
	}
	return {type = {kind = .Any}}
}

compile_context_set :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	key := schema.field(builder, object, "key")
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_context_set.id, engine.node_operand(key), engine.node_operand(value))
}

typecheck_context_set :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	// Both operands are required: the text key, then the stored value.
	operands := engine.expect_operands(program, node, 2) or_return
	key := engine.node_ref(operands[0]) or_return
	if types[key].kind != .Text && types[key].kind != .Any {
		return .Type_Error
	}
	_ = engine.node_ref(operands[1]) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_context_set :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	key := engine.resolve_string_operand(running_engine, operands[0]) or_return
	if strings.has_prefix(key, engine.RESERVED_PREFIX) {
		return nil, .Reserved_Key
	}
	if running_engine.run_context == nil {
		return nil, .Missing_Context
	}
	value := engine.resolve_operand(running_engine, operands[1]) or_return
	engine.store(running_engine.run_context, key, value)
	return value, .None
}

verify_context_set :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
