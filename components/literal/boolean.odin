package literal

// boolean — value: true|false — a literal boolean. node.a holds it as 0 or 1.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_boolean := blueprint.Specification {
	id          = .Boolean,
	name        = "boolean",
	description = "A literal boolean value.",
	input       = {{name = "value", description = "The boolean itself.", shape = .Boolean_Literal}},
	output      = {kind = .Boolean},
	validate    = validate_literal_boolean,
	compile     = compile_literal_boolean,
	typecheck   = typecheck_literal_boolean,
	resolve     = resolve_literal_boolean,
	verify      = verify_literal_boolean,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_boolean :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_literal_boolean)
	return {type = {kind = .Boolean}}
}

compile_literal_boolean :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value: u32 = blueprint.boolean_of(object, "value") ? 1 : 0
	return blueprint.push(builder, {kind = specification_literal_boolean.id, a = value})
}

typecheck_literal_boolean :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a > 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .Boolean}
	return .None
}

resolve_literal_boolean :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	return node.a != 0, .None
}

verify_literal_boolean :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
