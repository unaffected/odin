package guard

// between — value, minimum, maximum: number components — outputs a toggle:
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
	output      = {kind = .Toggle},
	validate    = validate_guard_between,
	compile     = compile_guard_between,
	typecheck   = typecheck_guard_between,
	resolve     = resolve_guard_between,
	verify      = verify_guard_between,
	pure        = true,
}

validate_guard_between :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_between)
	return {type = {kind = .Toggle}}
}

compile_guard_between :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	minimum := schema.field(builder, object, "minimum")
	maximum := schema.field(builder, object, "maximum")
	return schema.push(builder, schema_guard_between.id, engine.node_operand(value), engine.node_operand(minimum), engine.node_operand(maximum))
}

typecheck_guard_between :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand_trio(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_between :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	minimum := engine.resolve_number_operand(running_engine, operands[1]) or_return
	maximum := engine.resolve_number_operand(running_engine, operands[2]) or_return
	return minimum < value && value < maximum, .None
}

verify_guard_between :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
