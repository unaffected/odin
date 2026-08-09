package guard

// greater_or_equal — left, right: number components — outputs a boolean: is left at least right?

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_greater_or_equal := blueprint.Specification {
	id          = .Greater_Or_Equal,
	name        = "greater_or_equal",
	description = "Whether the left number is at least the right.",
	input       = {
		{name = "left", description = "The left operand.", shape = .Component, produces = {kind = .Number}},
		{name = "right", description = "The right operand.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_greater_or_equal,
	compile     = compile_guard_greater_or_equal,
	typecheck   = typecheck_guard_greater_or_equal,
	resolve     = resolve_guard_greater_or_equal,
	verify      = verify_guard_greater_or_equal,
	pure        = true,
	layout      = .Two,
}

validate_guard_greater_or_equal :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_greater_or_equal)
	return {type = {kind = .Boolean}}
}

compile_guard_greater_or_equal :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	left := blueprint.emit_field(builder, object, "left")
	right := blueprint.emit_field(builder, object, "right")
	return blueprint.push(builder, {kind = specification_guard_greater_or_equal.id, a = left, b = right})
}

typecheck_guard_greater_or_equal :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_greater_or_equal :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	left := machine.resolve_number_operand(running_machine, node.a) or_return
	right := machine.resolve_number_operand(running_machine, node.b) or_return
	return left >= right, .None
}

verify_guard_greater_or_equal :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
