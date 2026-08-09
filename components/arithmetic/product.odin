package arithmetic

// product — left, right: number components — outputs their product.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_arithmetic_product := schema.Schema {
	id          = .Product,
	name        = "product",
	description = "Multiplies two numbers.",
	input       = {
		{name = "left", description = "The left operand.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The right operand.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Number},
	validate    = validate_arithmetic_product,
	compile     = compile_arithmetic_product,
	typecheck   = typecheck_arithmetic_product,
	resolve     = resolve_arithmetic_product,
	verify      = verify_arithmetic_product,
	pure        = true,
}

validate_arithmetic_product :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_arithmetic_product)
	return {type = {kind = .Number}}
}

compile_arithmetic_product :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	left := schema.field(builder, object, "left")
	right := schema.field(builder, object, "right")
	return schema.push(builder, schema_arithmetic_product.id, engine.node_operand(left), engine.node_operand(right))
}

typecheck_arithmetic_product :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(program, node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_product :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	left := engine.resolve_number_operand(running_engine, operands[0]) or_return
	right := engine.resolve_number_operand(running_engine, operands[1]) or_return
	return left * right, .None
}

verify_arithmetic_product :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
