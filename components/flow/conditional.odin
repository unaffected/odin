package flow

// conditional — condition: boolean component, on_pass: component,
// on_fail?: component — resolves the condition (node.a), then runs on_pass
// (node.b) or on_fail (node.c, NIL_INDEX when absent). Outputs the branch's
// value; its static type is the join of the branches — their type when they
// agree, Any only when they genuinely diverge.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_flow_conditional := blueprint.Specification {
	id          = .Conditional,
	name        = "conditional",
	description = "Runs on_pass when the condition is true, on_fail otherwise.",
	input       = {
		{name = "condition", description = "The boolean that picks the branch.", shape = .Component, produces = {kind = .Boolean}},
		{name = "on_pass", description = "The component to run when the condition is true.", shape = .Component, produces = {kind = .Any}},
		{name = "on_fail", description = "The component to run when the condition is false; outputs null when absent.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any}, // the branches decide
	validate    = validate_flow_conditional,
	compile     = compile_flow_conditional,
	typecheck   = typecheck_flow_conditional,
	resolve     = resolve_flow_conditional,
	verify      = verify_flow_conditional,
	pure        = true,
	layout      = .Two_Optional,
}

validate_flow_conditional :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_flow_conditional)
	pass := checked[1].produced
	fail := blueprint.Produced {
		type = {kind = .Null},
	}
	if checked[2].present {
		fail = checked[2].produced
	}
	if pass.poisoned || fail.poisoned {
		return blueprint.POISONED
	}
	return {type = machine.join(pass.type, fail.type)}
}

compile_flow_conditional :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	condition := blueprint.emit_field(builder, object, "condition")
	on_pass := blueprint.emit_field(builder, object, "on_pass")
	on_fail := blueprint.emit_optional_field(builder, object, "on_fail")
	return blueprint.push(builder, {kind = specification_flow_conditional.id, a = condition, b = on_pass, c = on_fail})
}

typecheck_flow_conditional :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}

	if types[node.a].kind != .Boolean {
		return .Type_Error
	}
	
	pass_type := types[node.b]
	fail_type := machine.Type {
		kind = .Null,
	}
	if node.c != machine.NIL_INDEX {
		if node.c >= index {
			return .Invalid_Child
		}
		fail_type = types[node.c]
	}
	types[index] = machine.join(pass_type, fail_type)
	return .None
}

resolve_flow_conditional :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	passed := machine.resolve_boolean_operand(running_machine, node.a) or_return
	if passed {
		return machine.resolve(running_machine, node.b)
	}
	if node.c == machine.NIL_INDEX {
		return nil, .None
	}
	return machine.resolve(running_machine, node.c)
}

verify_flow_conditional :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	// The output is the chosen branch's value, and that branch already
	// verified it.
	return machine.verify_output(result, .Any)
}
