package guard

// greater_or_equal — left, right: number components — outputs a boolean: is left at least right?

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_greater_or_equal := schema.Schema {
	id          = .Greater_Or_Equal,
	name        = "greater_or_equal",
	description = "Whether the left number is at least the right.",
	input       = {
		{name = "left", description = "The left operand.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The right operand.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_greater_or_equal,
	compile     = compile_guard_greater_or_equal,
	typecheck   = typecheck_guard_greater_or_equal,
	resolve     = resolve_guard_greater_or_equal,
	verify      = verify_guard_greater_or_equal,
	pure        = true,
	layout      = .Two,
}

validate_guard_greater_or_equal :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_greater_or_equal)
	return {type = {kind = .Boolean}}
}

compile_guard_greater_or_equal :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	left := schema.field(builder, object, "left")
	right := schema.field(builder, object, "right")
	return schema.push(builder, {kind = schema_guard_greater_or_equal.id, a = left, b = right})
}

typecheck_guard_greater_or_equal :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_greater_or_equal :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	left := engine.resolve_number_operand(running_engine, node.a) or_return
	right := engine.resolve_number_operand(running_engine, node.b) or_return
	return left >= right, .None
}

verify_guard_greater_or_equal :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
