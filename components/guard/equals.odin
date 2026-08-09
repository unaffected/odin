package guard

// equals — left, right: any components — outputs a boolean: are the two
// values deeply equal? Arrays compare element by element, objects property
// by property; a number is never equal to a string.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_guard_equals := blueprint.Specification {
	id          = .Equals,
	name        = "equals",
	description = "Whether two values are deeply equal.",
	input       = {
		{name = "left", description = "The left value.", shape = .Component, produces = {kind = .Any}},
		{name = "right", description = "The right value.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_equals,
	compile     = compile_guard_equals,
	typecheck   = typecheck_guard_equals,
	resolve     = resolve_guard_equals,
	verify      = verify_guard_equals,
	pure        = true,
	layout      = .Two,
}

validate_guard_equals :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_guard_equals)
	return {type = {kind = .Boolean}}
}

compile_guard_equals :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	left := blueprint.emit_field(builder, object, "left")
	right := blueprint.emit_field(builder, object, "right")
	return blueprint.push(builder, {kind = specification_guard_equals.id, a = left, b = right})
}

typecheck_guard_equals :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_equals :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	left := machine.resolve(running_machine, node.a) or_return
	right := machine.resolve(running_machine, node.b) or_return
	return machine.equal_values(left, right), .None
}

verify_guard_equals :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
