package logic

// some — conditions: [boolean components] — true when at least one condition
// is true. Short-circuits on the first true condition.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_logic_some := blueprint.Specification {
	id          = .Some,
	name        = "some",
	description = "Whether at least one condition is true; stops at the first true one.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Component_List, produces = {kind = .Boolean}}},
	output      = {kind = .Boolean},
	validate    = validate_logic_some,
	compile     = compile_logic_some,
	typecheck   = typecheck_logic_some,
	resolve     = resolve_logic_some,
	verify      = verify_logic_some,
	pure        = true,
	layout      = .Pool,
}

validate_logic_some :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_logic_some)
	return {type = {kind = .Boolean}}
}

compile_logic_some :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	offset, count := blueprint.emit_list_field(builder, object, "conditions")
	return blueprint.push(builder, {kind = specification_logic_some.id, a = offset, b = count})
}

typecheck_logic_some :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_logic_some :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	conditions := machine.children_of(running_machine, node) or_return
	for condition in conditions {
		passed := machine.resolve_boolean_operand(running_machine, condition) or_return
		if passed {
			return true, .None
		}
	}
	return false, .None
}

verify_logic_some :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
