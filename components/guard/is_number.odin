package guard

// is_number — value: any component — outputs a boolean: whether the value is a number.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_is_number := blueprint.Specification {
	id          = .Is_Number,
	name        = "is_number",
	description = "Whether the value is a number.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_number,
	compile     = compile_guard_is_number,
	typecheck   = typecheck_guard_is_number,
	resolve     = resolve_guard_is_number,
	verify      = verify_guard_is_number,
	pure        = true,
	layout      = .One,
}

validate_guard_is_number :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_is_number)
	return {type = {kind = .Boolean}}
}

compile_guard_is_number :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_guard_is_number.id, a = value})
}

typecheck_guard_is_number :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_number :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve(running_machine, node.a) or_return
	_, is_number_value := value.(f64)
	return is_number_value, .None
}

verify_guard_is_number :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
