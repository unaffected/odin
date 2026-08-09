package guard

// positive — value: number component — outputs a boolean: Whether the number exceeds zero.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_positive := blueprint.Specification {
	id          = .Positive,
	name        = "positive",
	description = "Whether the number exceeds zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_positive,
	compile     = compile_guard_positive,
	typecheck   = typecheck_guard_positive,
	resolve     = resolve_guard_positive,
	verify      = verify_guard_positive,
	pure        = true,
	layout      = .One,
}

validate_guard_positive :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_positive)
	return {type = {kind = .Boolean}}
}

compile_guard_positive :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_guard_positive.id, a = value})
}

typecheck_guard_positive :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operand(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_positive :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	return value > 0, .None
}

verify_guard_positive :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
