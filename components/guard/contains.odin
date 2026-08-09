package guard

// contains — value, search: string components — outputs a boolean:
// Whether the string contains the search text.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_guard_contains := blueprint.Specification {
	id          = .Contains,
	name        = "contains",
	description = "Whether the string contains the search text.",
	input       = {
		{name = "value", description = "The string to test.", shape = .Component, produces = {kind = .String}},
		{name = "search", description = "The text to look for.", shape = .Component, produces = {kind = .String}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_contains,
	compile     = compile_guard_contains,
	typecheck   = typecheck_guard_contains,
	resolve     = resolve_guard_contains,
	verify      = verify_guard_contains,
	pure        = true,
	layout      = .Two,
}

validate_guard_contains :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_contains)
	return {type = {kind = .Boolean}}
}

compile_guard_contains :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	search := blueprint.emit_field(builder, object, "search")
	return blueprint.push(builder, {kind = specification_guard_contains.id, a = value, b = search})
}

typecheck_guard_contains :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operands(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_contains :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_string_operand(running_machine, node.a) or_return
	search := machine.resolve_string_operand(running_machine, node.b) or_return
	return strings.contains(value, search), .None
}

verify_guard_contains :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
