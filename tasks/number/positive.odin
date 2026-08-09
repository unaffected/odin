package number

// positive — value: number task — outputs a toggle: Whether the number exceeds zero.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_number_positive := schema.Schema {
	id          = .Positive,
	name        = "number.positive",
	description = "Whether the number exceeds zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_number_positive,
	compile     = compile_number_positive,
	typecheck   = typecheck_number_positive,
	resolve     = resolve_number_positive,
	verify      = verify_number_positive,
	pure        = true,
}

validate_number_positive :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_positive)
	return {type = {kind = .Toggle}}
}

compile_number_positive :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_number_positive.id, engine.node_operand(value))
}

typecheck_number_positive :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_number_positive :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	return value > 0, .None
}

verify_number_positive :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
