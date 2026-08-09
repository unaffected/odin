package guard

// starts_with — value, prefix: text components — outputs a toggle:
// Whether the string starts with the prefix.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_guard_starts_with := schema.Schema {
	id          = .Starts_With,
	name        = "starts_with",
	description = "Whether the text starts with the prefix.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Component, produces = {kind = .Text}},
		{name = "prefix", description = "The text the value must start with.", shape = .Component, produces = {kind = .Text}},
	},
	output      = {kind = .Toggle},
	validate    = validate_guard_starts_with,
	compile     = compile_guard_starts_with,
	typecheck   = typecheck_guard_starts_with,
	resolve     = resolve_guard_starts_with,
	verify      = verify_guard_starts_with,
	pure        = true,
	layout      = .Two,
}

validate_guard_starts_with :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_starts_with)
	return {type = {kind = .Toggle}}
}

compile_guard_starts_with :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	prefix := schema.field(builder, object, "prefix")
	return schema.push(builder, {kind = schema_guard_starts_with.id, a = value, b = prefix})
}

typecheck_guard_starts_with :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_starts_with :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve_string_operand(running_engine, node.a) or_return
	prefix := engine.resolve_string_operand(running_engine, node.b) or_return
	return strings.has_prefix(value, prefix), .None
}

verify_guard_starts_with :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
