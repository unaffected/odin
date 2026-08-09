package flow

// sequence — steps: [components] — runs its steps in order and outputs the
// value of the last one; null when empty.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_flow_sequence := schema.Schema {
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
}

validate_flow_sequence :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_flow_sequence)
	steps := checked[0]
	if !steps.present || steps.produced.poisoned {
		return schema.POISONED
	}
	if len(steps.elements) == 0 {
		return {type = {kind = .Null}}
	}
	return steps.elements[len(steps.elements) - 1]
}

compile_flow_sequence :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_flow_sequence.id, ..schema.list_field(builder, object, "steps"))
}

typecheck_flow_sequence :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	last := engine.Type {
		kind = .Null,
	}
	for operand in engine.operands_of(program, node) {
		child := engine.node_ref(operand) or_return
		last = types[child]
	}
	types[index] = last
	return .None
}

resolve_flow_sequence :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	steps := engine.operands(running_engine, node) or_return
	last: engine.Value
	for step in steps {
		last = engine.resolve_operand(running_engine, step) or_return
	}
	return last, .None
}

verify_flow_sequence :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	// The output is the last step's value, and that step already verified it.
	return engine.verify_output(result, .Any)
}
