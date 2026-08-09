package guard

// ends_with — value, suffix: text components — outputs a toggle:
// Whether the string ends with the suffix.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_guard_ends_with := schema.Schema {
	id          = .Ends_With,
	name        = "ends_with",
	description = "Whether the text ends with the suffix.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Component, produces = {kind = .Text}},
		{name = "suffix", description = "The text the value must end with.", shape = .Component, produces = {kind = .Text}},
	},
	output      = {kind = .Toggle},
	validate    = validate_guard_ends_with,
	compile     = compile_guard_ends_with,
	typecheck   = typecheck_guard_ends_with,
	resolve     = resolve_guard_ends_with,
	verify      = verify_guard_ends_with,
	pure        = true,
}

validate_guard_ends_with :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_ends_with)
	return {type = {kind = .Toggle}}
}

compile_guard_ends_with :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	suffix := schema.field(builder, object, "suffix")
	return schema.push(builder, schema_guard_ends_with.id, engine.node_operand(value), engine.node_operand(suffix))
}

typecheck_guard_ends_with :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_ends_with :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	suffix := engine.resolve_string_operand(running_engine, operands[1]) or_return
	return strings.has_suffix(value, suffix), .None
}

verify_guard_ends_with :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
