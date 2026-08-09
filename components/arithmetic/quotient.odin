package arithmetic

// quotient — left, right: number components — outputs their quotient.
// Division by zero is a run-time error, never a crash.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_arithmetic_quotient := blueprint.Specification {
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

validate_arithmetic_quotient :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_arithmetic_quotient)
	return {type = {kind = .Number}}
}

compile_arithmetic_quotient :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	left := blueprint.emit_field(builder, object, "left")
	right := blueprint.emit_field(builder, object, "right")
	return blueprint.push(builder, {kind = specification_arithmetic_quotient.id, a = left, b = right})
}

typecheck_arithmetic_quotient :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_quotient :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	left := machine.resolve_number_operand(running_machine, node.a) or_return
	right := machine.resolve_number_operand(running_machine, node.b) or_return
	if right == 0 {
		return nil, .Division_By_Zero
	}
	return left / right, .None
}

verify_arithmetic_quotient :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
