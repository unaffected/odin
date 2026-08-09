package guard

// between_or_equal — value, minimum, maximum: number components — outputs a boolean:
// does the value lie inside the range, bounds included? An inverted range simply matches nothing.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_between_or_equal := blueprint.Specification {
	id          = .Between_Or_Equal,
	name        = "between_or_equal",
	description = "Whether the value lies between the bounds, inclusive.",
	input       = {
		{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}},
		{name = "minimum", description = "The lower bound.", shape = .Component, produces = {kind = .Number}},
		{name = "maximum", description = "The upper bound.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_between_or_equal,
	compile     = compile_guard_between_or_equal,
	typecheck   = typecheck_guard_between_or_equal,
	resolve     = resolve_guard_between_or_equal,
	verify      = verify_guard_between_or_equal,
	pure        = true,
	layout      = .Three,
}

validate_guard_between_or_equal :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_between_or_equal)
	return {type = {kind = .Boolean}}
}

compile_guard_between_or_equal :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	minimum := blueprint.emit_field(builder, object, "minimum")
	maximum := blueprint.emit_field(builder, object, "maximum")
	return blueprint.push(builder, {kind = specification_guard_between_or_equal.id, a = value, b = minimum, c = maximum})
}

typecheck_guard_between_or_equal :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operand_trio(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_between_or_equal :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	minimum := machine.resolve_number_operand(running_machine, node.b) or_return
	maximum := machine.resolve_number_operand(running_machine, node.c) or_return
	return minimum <= value && value <= maximum, .None
}

verify_guard_between_or_equal :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
