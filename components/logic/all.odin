package logic

// all — conditions: [boolean components] — true when every condition is
// true. Short-circuits on the first false condition.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_logic_all := blueprint.Specification {
	id          = .All,
	name        = "all",
	description = "Whether every condition is true; stops at the first false one.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Component_List, produces = {kind = .Boolean}}},
	output      = {kind = .Boolean},
	validate    = validate_logic_all,
	compile     = compile_logic_all,
	typecheck   = typecheck_logic_all,
	resolve     = resolve_logic_all,
	verify      = verify_logic_all,
	pure        = true,
	layout      = .Pool,
}

validate_logic_all :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_logic_all)
	return {type = {kind = .Boolean}}
}

compile_logic_all :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	offset, count := blueprint.emit_list_field(builder, object, "conditions")
	return blueprint.push(builder, {kind = specification_logic_all.id, a = offset, b = count})
}

typecheck_logic_all :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_logic_all :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	conditions := machine.children_of(running_machine, node) or_return
	for condition in conditions {
		passed := machine.resolve_boolean_operand(running_machine, condition) or_return
		if !passed {
			return false, .None
		}
	}
	return true, .None
}

verify_logic_all :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
