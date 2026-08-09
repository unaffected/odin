package guard

// integer — value: number component — outputs a boolean: Whether the number is a whole number.

import "core:encoding/json"
import "core:math"

import "../../blueprint"
import "../../machine"

specification_guard_integer := blueprint.Specification {
	id          = .Integer,
	name        = "integer",
	description = "Whether the number is a whole number.",
	input       = {{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_integer,
	compile     = compile_guard_integer,
	typecheck   = typecheck_guard_integer,
	resolve     = resolve_guard_integer,
	verify      = verify_guard_integer,
	pure        = true,
	layout      = .One,
}

validate_guard_integer :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_integer)
	return {type = {kind = .Boolean}}
}

compile_guard_integer :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_guard_integer.id, a = value})
}

typecheck_guard_integer :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operand(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_integer :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	return math.floor(value) == value && !math.is_inf(value), .None
}

verify_guard_integer :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
