package number

// divisible — value, divisor: number tasks — outputs a toggle: does
// the divisor divide the value evenly? A zero divisor is a run-time error,
// matching quotient and remainder.

import "core:encoding/json"
import "core:math"

import "../../schema"
import "../../engine"

schema_number_multiple_of := schema.Schema {
	id          = .Multiple_Of,
	name        = "number.multiple_of",
	description = "Whether the divisor divides the value evenly; a zero divisor is an error.",
	input       = {
		{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}},
		{name = "divisor", description = "The divisor.", shape = .Task, produces = {kind = .Number}},
	},
	output      = {kind = .Toggle},
	validate    = validate_number_multiple_of,
	compile     = compile_number_multiple_of,
	typecheck   = typecheck_number_multiple_of,
	resolve     = resolve_number_multiple_of,
	verify      = verify_number_multiple_of,
	pure        = true,
}

validate_number_multiple_of :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_multiple_of)
	return {type = {kind = .Toggle}}
}

compile_number_multiple_of :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	divisor := schema.field(builder, object, "divisor")
	return schema.push(builder, schema_number_multiple_of.id, engine.node_operand(value), engine.node_operand(divisor))
}

typecheck_number_multiple_of :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_number_multiple_of :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	divisor := engine.resolve_number_operand(running_engine, operands[1]) or_return
	if divisor == 0 {
		return nil, .Division_By_Zero
	}
	return math.mod(value, divisor) == 0, .None
}

verify_number_multiple_of :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
