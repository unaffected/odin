package number

// finite — value: number task — outputs a toggle: is the number neither
// +Infinity, -Infinity, nor NaN? Never folds at compile time — an authored
// literal is always finite, and the interesting cases (a division whose
// divisor is zero, a parsed value gone wrong) only exist at run time.

import "core:encoding/json"
import "core:math"

import "../../schema"
import "../../engine"

schema_number_finite := schema.Schema {
	id          = .Finite,
	name        = "number.finite",
	description = "Whether the number is neither positive nor negative infinity nor NaN.",
	input       = {{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_number_finite,
	compile     = compile_number_finite,
	typecheck   = typecheck_number_finite,
	resolve     = resolve_number_finite,
	verify      = verify_number_finite,
	pure        = true,
}

validate_number_finite :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_finite)
	return {type = {kind = .Toggle}}
}

compile_number_finite :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_number_finite.id, engine.node_operand(value))
}

typecheck_number_finite :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_number_finite :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	return !math.is_inf(value) && !math.is_nan(value), .None
}

verify_number_finite :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
