package literal

// number — value: number — a literal number. node.value holds it.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_number := blueprint.Specification {
	id          = .Number,
	name        = "number",
	description = "A literal number value.",
	input       = {{name = "value", description = "The number itself.", shape = .Number_Literal}},
	output      = {kind = .Number},
	validate    = validate_literal_number,
	compile     = compile_literal_number,
	typecheck   = typecheck_literal_number,
	resolve     = resolve_literal_number,
	verify      = verify_literal_number,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_number :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_literal_number)
	return {type = {kind = .Number}}
}

compile_literal_number :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	return blueprint.push(builder, {kind = specification_literal_number.id, value = blueprint.number_of(object, "value")})
}

typecheck_literal_number :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	types[index] = {kind = .Number}
	return .None
}

resolve_literal_number :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	return node.value, .None
}

verify_literal_number :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
