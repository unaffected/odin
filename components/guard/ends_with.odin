package guard

// ends_with — value, suffix: string components — outputs a boolean:
// Whether the string ends with the suffix.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_guard_ends_with := blueprint.Specification {
	id          = .Ends_With,
	name        = "ends_with",
	description = "Whether the string ends with the suffix.",
	input       = {
		{name = "value", description = "The string to test.", shape = .Component, produces = {kind = .String}},
		{name = "suffix", description = "The text the string must end with.", shape = .Component, produces = {kind = .String}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_ends_with,
	compile     = compile_guard_ends_with,
	typecheck   = typecheck_guard_ends_with,
	resolve     = resolve_guard_ends_with,
	verify      = verify_guard_ends_with,
	pure        = true,
	layout      = .Two,
}

validate_guard_ends_with :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_ends_with)
	return {type = {kind = .Boolean}}
}

compile_guard_ends_with :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	suffix := blueprint.emit_field(builder, object, "suffix")
	return blueprint.push(builder, {kind = specification_guard_ends_with.id, a = value, b = suffix})
}

typecheck_guard_ends_with :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_ends_with :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_string_operand(running_machine, node.a) or_return
	suffix := machine.resolve_string_operand(running_machine, node.b) or_return
	return strings.has_suffix(value, suffix), .None
}

verify_guard_ends_with :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
