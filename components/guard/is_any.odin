package guard

// is_any — value: any component — outputs a boolean: whether the value exists at all; always true.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_is_any := blueprint.Specification {
	id          = .Is_Any,
	name        = "is_any",
	description = "Whether the value exists at all; always true.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_is_any,
	compile     = compile_guard_is_any,
	typecheck   = typecheck_guard_is_any,
	resolve     = resolve_guard_is_any,
	verify      = verify_guard_is_any,
	pure        = true,
	layout      = .One,
}

validate_guard_is_any :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_is_any)
	return {type = {kind = .Boolean}}
}

compile_guard_is_any :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_guard_is_any.id, a = value})
}

typecheck_guard_is_any :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_is_any :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve(running_machine, node.a) or_return
	_ = value
	return true, .None
}

verify_guard_is_any :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
