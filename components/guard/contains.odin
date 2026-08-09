package guard

// contains — value, search: text components — outputs a toggle:
// Whether the string contains the search text.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_guard_contains := schema.Schema {
	id          = .Contains,
	name        = "contains",
	description = "Whether the text contains the search text.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Component, produces = {kind = .Text}},
		{name = "search", description = "The text to look for.", shape = .Component, produces = {kind = .Text}},
	},
	output      = {kind = .Toggle},
	validate    = validate_guard_contains,
	compile     = compile_guard_contains,
	typecheck   = typecheck_guard_contains,
	resolve     = resolve_guard_contains,
	verify      = verify_guard_contains,
	pure        = true,
}

validate_guard_contains :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_contains)
	return {type = {kind = .Toggle}}
}

compile_guard_contains :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	search := schema.field(builder, object, "search")
	return schema.push(builder, schema_guard_contains.id, engine.node_operand(value), engine.node_operand(search))
}

typecheck_guard_contains :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_contains :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	search := engine.resolve_string_operand(running_engine, operands[1]) or_return
	return strings.contains(value, search), .None
}

verify_guard_contains :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
