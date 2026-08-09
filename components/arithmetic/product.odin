package arithmetic

// product — left, right: number components — outputs their product.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_arithmetic_product := blueprint.Specification {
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
	layout      = .Two,
}

validate_arithmetic_product :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_arithmetic_product)
	return {type = {kind = .Number}}
}

compile_arithmetic_product :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	left := blueprint.emit_field(builder, object, "left")
	right := blueprint.emit_field(builder, object, "right")
	return blueprint.push(builder, {kind = specification_arithmetic_product.id, a = left, b = right})
}

typecheck_arithmetic_product :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_product :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	left := machine.resolve_number_operand(running_machine, node.a) or_return
	right := machine.resolve_number_operand(running_machine, node.b) or_return
	return left * right, .None
}

verify_arithmetic_product :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
