package arithmetic

// remainder — left, right: number components — float modulo (fmod), not an
// integer-truncating remainder. Modulo by zero is a run-time error.

import "core:encoding/json"
import "core:math"

import "../../blueprint"
import "../../machine"

specification_arithmetic_remainder := blueprint.Specification {
	id          = .Remainder,
	name        = "remainder",
	description = "The float remainder of dividing the left number by the right; modulo by zero is an error.",
	input       = {
		{name = "left", description = "The dividend.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The divisor.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Number},
	validate    = validate_arithmetic_remainder,
	compile     = compile_arithmetic_remainder,
	typecheck   = typecheck_arithmetic_remainder,
	resolve     = resolve_arithmetic_remainder,
	verify      = verify_arithmetic_remainder,
	pure        = true,
	layout      = .Two,
}

validate_arithmetic_remainder :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_arithmetic_remainder)
	return {type = {kind = .Number}}
}

compile_arithmetic_remainder :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	left := blueprint.emit_field(builder, object, "left")
	right := blueprint.emit_field(builder, object, "right")
	return blueprint.push(builder, {kind = specification_arithmetic_remainder.id, a = left, b = right})
}

typecheck_arithmetic_remainder :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_arithmetic_remainder :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	left := machine.resolve_number_operand(running_machine, node.a) or_return
	right := machine.resolve_number_operand(running_machine, node.b) or_return
	if right == 0 {
		return nil, .Division_By_Zero
	}
	return math.mod(left, right), .None
}

verify_arithmetic_remainder :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
