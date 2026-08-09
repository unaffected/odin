package guard

// between — value, minimum, maximum: number components — outputs a boolean:
// does the value lie strictly inside the range? An inverted range simply matches nothing.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_between := schema.Schema {
	id          = .Between,
	name        = "between",
	description = "Whether the value lies strictly between the bounds.",
	input       = {
		{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}},
		{name = "minimum", description = "The lower bound.", shape = .Component, produces = {kind = .Number}},
		{name = "maximum", description = "The upper bound.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_between,
	compile     = compile_guard_between,
	typecheck   = typecheck_guard_between,
	resolve     = resolve_guard_between,
	verify      = verify_guard_between,
	pure        = true,
	layout      = .Three,
}

validate_guard_between :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_between)
	return {type = {kind = .Boolean}}
}

compile_guard_between :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	minimum := schema.field(builder, object, "minimum")
	maximum := schema.field(builder, object, "maximum")
	return schema.push(builder, {kind = schema_guard_between.id, a = value, b = minimum, c = maximum})
}

typecheck_guard_between :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand_trio(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_between :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve_number_operand(running_engine, node.a) or_return
	minimum := engine.resolve_number_operand(running_engine, node.b) or_return
	maximum := engine.resolve_number_operand(running_engine, node.c) or_return
	return minimum < value && value < maximum, .None
}

verify_guard_between :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
