package arithmetic

// sum — left, right: number components — outputs their sum.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_arithmetic_sum := schema.Schema {
	id          = .Sum,
	name        = "sum",
	description = "Adds two numbers.",
	input       = {
		{name = "left", description = "The left operand.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The right operand.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Number},
	validate    = validate_arithmetic_sum,
	compile     = compile_arithmetic_sum,
	typecheck   = typecheck_arithmetic_sum,
	resolve     = resolve_arithmetic_sum,
	verify      = verify_arithmetic_sum,
	pure        = true,
}

validate_arithmetic_sum :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_arithmetic_sum)
	return {type = {kind = .Number}}
}

compile_arithmetic_sum :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	left := schema.field(builder, object, "left")
	right := schema.field(builder, object, "right")
	return schema.push(builder, schema_arithmetic_sum.id, engine.node_operand(left), engine.node_operand(right))
}

typecheck_arithmetic_sum :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(program, node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_sum :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	left := engine.resolve_number_operand(running_engine, operands[0]) or_return
	right := engine.resolve_number_operand(running_engine, operands[1]) or_return
	return left + right, .None
}

verify_arithmetic_sum :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
