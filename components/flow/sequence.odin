package flow

// sequence — steps: [components] — runs its steps in order and outputs the
// value of the last one; null when empty.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_flow_sequence := blueprint.Specification {
	id          = .Sequence,
	name        = "sequence",
	description = "Runs its steps in order and outputs the last step's value.",
	input       = {{name = "steps", description = "The components to run, in order.", shape = .Component_List, produces = {kind = .Any}}},
	output      = {kind = .Any}, // the last step decides
	validate    = validate_flow_sequence,
	compile     = compile_flow_sequence,
	typecheck   = typecheck_flow_sequence,
	resolve     = resolve_flow_sequence,
	verify      = verify_flow_sequence,
	pure        = true,
	layout      = .Pool,
}

validate_flow_sequence :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_flow_sequence)
	steps := checked[0]
	if !steps.present || steps.produced.poisoned {
		return blueprint.POISONED
	}
	if len(steps.elements) == 0 {
		return {type = {kind = .Null}}
	}
	return steps.elements[len(steps.elements) - 1]
}

compile_flow_sequence :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	offset, count := blueprint.emit_list_field(builder, object, "steps")
	return blueprint.push(builder, {kind = specification_flow_sequence.id, a = offset, b = count})
}

typecheck_flow_sequence :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if u64(node.a) + u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	last := machine.Type {
		kind = .Null,
	}
	for child in program.children[node.a:node.a + node.b] {
		if child >= index {
			return .Invalid_Child
		}
		last = types[child]
	}
	types[index] = last
	return .None
}

resolve_flow_sequence :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	steps := machine.children_of(running_machine, node) or_return
	last: machine.Value
	for step in steps {
		last = machine.resolve(running_machine, step) or_return
	}
	return last, .None
}

verify_flow_sequence :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	// The output is the last step's value, and that step already verified it.
	return machine.verify_output(result, .Any)
}
