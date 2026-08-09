package literal

// noop — {} — does nothing, outputs null.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_noop := blueprint.Specification {
	id          = .Noop,
	name        = "noop",
	description = "Does nothing and outputs null.",
	output      = {kind = .Null},
	validate    = validate_literal_noop,
	compile     = compile_literal_noop,
	typecheck   = typecheck_literal_noop,
	resolve     = resolve_literal_noop,
	verify      = verify_literal_noop,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_noop :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_literal_noop)
	return {type = {kind = .Null}}
}

compile_literal_noop :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	return blueprint.push(builder, {kind = specification_literal_noop.id})
}

typecheck_literal_noop :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	types[index] = {kind = .Null}
	return .None
}

resolve_literal_noop :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	return nil, .None
}

verify_literal_noop :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Null)
}
