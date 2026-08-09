package number

// negative — value: number task — outputs a toggle: Whether the number is below zero.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_number_negative := schema.Schema {
	id          = .Negative,
	name        = "number.negative",
	description = "Whether the number is below zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_number_negative,
	compile     = compile_number_negative,
	typecheck   = typecheck_number_negative,
	resolve     = resolve_number_negative,
	verify      = verify_number_negative,
	pure        = true,
}

validate_number_negative :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_negative)
	return {type = {kind = .Toggle}}
}

compile_number_negative :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_number_negative.id, engine.node_operand(value))
}

typecheck_number_negative :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_number_negative :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	return value < 0, .None
}

verify_number_negative :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
