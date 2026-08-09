package guard

// negative — value: number component — outputs a boolean: Whether the number is below zero.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_negative := blueprint.Specification {
	id          = .Negative,
	name        = "negative",
	description = "Whether the number is below zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_negative,
	compile     = compile_guard_negative,
	typecheck   = typecheck_guard_negative,
	resolve     = resolve_guard_negative,
	verify      = verify_guard_negative,
	pure        = true,
	layout      = .One,
}

validate_guard_negative :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_negative)
	return {type = {kind = .Boolean}}
}

compile_guard_negative :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_guard_negative.id, a = value})
}

typecheck_guard_negative :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operand(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_negative :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	return value < 0, .None
}

verify_guard_negative :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
