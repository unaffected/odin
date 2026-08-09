package value

// empty — value: any task — outputs a toggle: true for null, "", [], or
// {}; false for every number and toggle (they have no notion of
// emptiness). node.a = value.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_empty := schema.Schema {
	id          = .Empty,
	name        = "value.empty",
	description = "Whether the value is null, empty text, an empty list, or an empty dictionary.",
	input       = {{name = "value", description = "The value to test.", shape = .Task, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_value_empty,
	compile     = compile_value_empty,
	typecheck   = typecheck_value_empty,
	resolve     = resolve_value_empty,
	verify      = verify_value_empty,
	pure        = true,
}

validate_value_empty :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_empty)
	return {type = {kind = .Toggle}}
}

compile_value_empty :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_value_empty.id, engine.node_operand(value))
}

typecheck_value_empty :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_empty :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	if value == nil {
		return true, .None
	}
	switch content in value {
	case string:
		return len(content) == 0, .None
	case []engine.Value:
		return len(content) == 0, .None
	case map[string]engine.Value:
		return len(content) == 0, .None
	case bool, f64:
		return false, .None
	}
	return false, .None
}

verify_value_empty :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
