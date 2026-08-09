package guard

// between — value, minimum, maximum: number components — outputs a boolean:
// does the value lie strictly inside the range? An inverted range simply matches nothing.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_between := blueprint.Specification {
	id          = .Between,
	name        = "between",
	description = "Whether the value lies strictly between the bounds.",
	input       = {
		{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}},
		{name = "minimum", description = "The lower bound.", shape = .Component, produces = {kind = .Number}},
		{name = "maximum", description = "The upper bound.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_between,
	compile     = compile_guard_between,
	typecheck   = typecheck_guard_between,
	resolve     = resolve_guard_between,
	verify      = verify_guard_between,
	pure        = true,
	layout      = .Three,
}

validate_guard_between :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_between)
	return {type = {kind = .Boolean}}
}

compile_guard_between :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	minimum := blueprint.emit_field(builder, object, "minimum")
	maximum := blueprint.emit_field(builder, object, "maximum")
	return blueprint.push(builder, {kind = specification_guard_between.id, a = value, b = minimum, c = maximum})
}

typecheck_guard_between :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operand_trio(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_between :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_number_operand(running_machine, node.a) or_return
	minimum := machine.resolve_number_operand(running_machine, node.b) or_return
	maximum := machine.resolve_number_operand(running_machine, node.c) or_return
	return minimum < value && value < maximum, .None
}

verify_guard_between :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
