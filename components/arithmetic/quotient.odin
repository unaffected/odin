package arithmetic

// quotient — left, right: number components — outputs their quotient.
// Division by zero is a run-time error, never a crash.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_arithmetic_quotient := schema.Schema {
	id          = .Quotient,
	name        = "quotient",
	description = "Divides the left number by the right; division by zero is an error.",
	input       = {
		{name = "left", description = "The dividend.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The divisor.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Number},
	validate    = validate_arithmetic_quotient,
	compile     = compile_arithmetic_quotient,
	typecheck   = typecheck_arithmetic_quotient,
	resolve     = resolve_arithmetic_quotient,
	verify      = verify_arithmetic_quotient,
	pure        = true,
	layout      = .Two,
}

validate_arithmetic_quotient :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_arithmetic_quotient)
	return {type = {kind = .Number}}
}

compile_arithmetic_quotient :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	left := schema.field(builder, object, "left")
	right := schema.field(builder, object, "right")
	return schema.push(builder, {kind = schema_arithmetic_quotient.id, a = left, b = right})
}

typecheck_arithmetic_quotient :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_quotient :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	left := engine.resolve_number_operand(running_engine, node.a) or_return
	right := engine.resolve_number_operand(running_engine, node.b) or_return
	if right == 0 {
		return nil, .Division_By_Zero
	}
	return left / right, .None
}

verify_arithmetic_quotient :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
