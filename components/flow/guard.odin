package flow

// guard — condition: boolean component, message: literal string — enforces
// a condition. True passes and outputs null, so a guard sits naturally as a
// sequence step; false fails the run with Guard_Failed, and the machine
// records the message for the host or CLI to report. This is the
// enforcement half of validation: predicates from the guard domain say
// whether, this component says or else. node.a is the condition node,
// node.b is the message string index.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_flow_guard := blueprint.Specification {
	id          = .Guard,
	name        = "guard",
	description = "Fails the run with the message when the condition is false.",
	input       = {
		{name = "condition", description = "The condition that must hold.", shape = .Component, produces = {kind = .Boolean}},
		{name = "message", description = "The message reported when the condition fails.", shape = .String_Literal},
	},
	output      = {kind = .Null},
	validate    = validate_flow_guard,
	compile     = compile_flow_guard,
	typecheck   = typecheck_flow_guard,
	resolve     = resolve_flow_guard,
	verify      = verify_flow_guard,
	pure        = true,
	layout      = .One,
}

validate_flow_guard :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_flow_guard)
	return {type = {kind = .Null}}
}

compile_flow_guard :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	condition := blueprint.emit_field(builder, object, "condition")
	message := blueprint.string_of(object, "message")
	return blueprint.push(builder, {kind = specification_flow_guard.id, a = condition, b = blueprint.intern(builder, message)})
}

typecheck_flow_guard :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .Boolean {
		return .Type_Error
	}
	if node.b >= u32(len(program.strings)) {
		return .Invalid_String
	}
	types[index] = {kind = .Null}
	return .None
}

resolve_flow_guard :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	if node.b >= u32(len(running_machine.program.strings)) {
		return nil, .Invalid_Node
	}
	passed := machine.resolve_boolean_operand(running_machine, node.a) or_return
	if !passed {
		running_machine.failed_guard_message = running_machine.program.strings[node.b]
		return nil, .Guard_Failed
	}
	return nil, .None
}

verify_flow_guard :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Null)
}
