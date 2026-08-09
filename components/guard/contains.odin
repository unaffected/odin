package guard

// contains — value, search: string components — outputs a boolean:
// Whether the string contains the search text.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_guard_contains := schema.Schema {
	id          = .Contains,
	name        = "contains",
	description = "Whether the string contains the search text.",
	input       = {
		{name = "value", description = "The string to test.", shape = .Component, produces = {kind = .String}},
		{name = "search", description = "The text to look for.", shape = .Component, produces = {kind = .String}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_contains,
	compile     = compile_guard_contains,
	typecheck   = typecheck_guard_contains,
	resolve     = resolve_guard_contains,
	verify      = verify_guard_contains,
	pure        = true,
	layout      = .Two,
}

validate_guard_contains :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_contains)
	return {type = {kind = .Boolean}}
}

compile_guard_contains :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	search := schema.field(builder, object, "search")
	return schema.push(builder, {kind = schema_guard_contains.id, a = value, b = search})
}

typecheck_guard_contains :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_contains :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve_string_operand(running_engine, node.a) or_return
	search := engine.resolve_string_operand(running_engine, node.b) or_return
	return strings.contains(value, search), .None
}

verify_guard_contains :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
