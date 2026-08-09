package guard

// divisible — value, divisor: number components — outputs a boolean: does
// the divisor divide the value evenly? A zero divisor is a run-time error,
// matching quotient and remainder.

import "core:encoding/json"
import "core:math"

import "../../blueprint"
import "../../machine"

specification_guard_divisible := blueprint.Specification {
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

validate_guard_divisible :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_divisible)
	return {type = {kind = .Boolean}}
}

compile_guard_divisible :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	divisor := blueprint.emit_field(builder, object, "divisor")
	return blueprint.push(builder, {kind = specification_guard_divisible.id, a = value, b = divisor})
}

typecheck_guard_divisible :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_divisible :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	divisor := machine.resolve_number_operand(running_machine, node.b) or_return
	if divisor == 0 {
		return nil, .Division_By_Zero
	}
	return math.mod(value, divisor) == 0, .None
}

verify_guard_divisible :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
