package literal

// null — {} — the literal null value.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_null := blueprint.Specification {
	id          = .Null,
	name        = "null",
	description = "The literal null value.",
	output      = {kind = .Null},
	validate    = validate_literal_null,
	compile     = compile_literal_null,
	typecheck   = typecheck_literal_null,
	resolve     = resolve_literal_null,
	verify      = verify_literal_null,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_null :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_literal_null)
	return {type = {kind = .Null}}
}

compile_literal_null :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	return blueprint.push(builder, {kind = specification_literal_null.id})
}

typecheck_literal_null :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_literal_null :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	return nil, .None
}

verify_literal_null :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Null)
}
