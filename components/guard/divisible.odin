package guard

// divisible — value, divisor: number components — outputs a boolean: does
// the divisor divide the value evenly? A zero divisor is a run-time error,
// matching quotient and remainder.

import "core:encoding/json"
import "core:math"

import "../../schema"
import "../../engine"

schema_guard_divisible := schema.Schema {
	id          = .Divisible,
	name        = "divisible",
	description = "Whether the divisor divides the value evenly; a zero divisor is an error.",
	input       = {
		{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}},
		{name = "divisor", description = "The divisor.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_divisible,
	compile     = compile_guard_divisible,
	typecheck   = typecheck_guard_divisible,
	resolve     = resolve_guard_divisible,
	verify      = verify_guard_divisible,
	pure        = true,
	layout      = .Two,
}

validate_guard_divisible :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_divisible)
	return {type = {kind = .Boolean}}
}

compile_guard_divisible :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	divisor := schema.field(builder, object, "divisor")
	return schema.push(builder, {kind = schema_guard_divisible.id, a = value, b = divisor})
}

typecheck_guard_divisible :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_divisible :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve_number_operand(running_engine, node.a) or_return
	divisor := engine.resolve_number_operand(running_engine, node.b) or_return
	if divisor == 0 {
		return nil, .Division_By_Zero
	}
	return math.mod(value, divisor) == 0, .None
}

verify_guard_divisible :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
