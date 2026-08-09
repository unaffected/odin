package flow

// conditional — condition: toggle task, on_pass: task,
// on_fail?: task — resolves the condition, then runs on_pass or
// on_fail (a third node-ref operand, present only when authored). Outputs
// the branch's value; its static type is the join of the branches — their
// type when they agree, Any only when they genuinely diverge.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_flow_conditional := schema.Schema {
	id          = .Conditional,
	name        = "flow.conditional",
	description = "Runs on_pass when the condition is true, on_fail otherwise.",
	input       = {
		{name = "condition", description = "The toggle that picks the branch.", shape = .Task, produces = {kind = .Toggle}},
		{name = "on_pass", description = "The task to run when the condition is true.", shape = .Task, produces = {kind = .Any}},
		{name = "on_fail", description = "The task to run when the condition is false; outputs null when absent.", shape = .Task, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any}, // the branches decide
	validate    = validate_flow_conditional,
	compile     = compile_flow_conditional,
	typecheck   = typecheck_flow_conditional,
	resolve     = resolve_flow_conditional,
	verify      = verify_flow_conditional,
	pure        = true,
}

validate_flow_conditional :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_flow_conditional)
	pass := checked[1].produced
	fail := schema.Produced {
		type = {kind = .Null},
	}
	if checked[2].present {
		fail = checked[2].produced
	}
	if pass.poisoned || fail.poisoned {
		return schema.POISONED
	}
	return {type = engine.join(pass.type, fail.type)}
}

compile_flow_conditional :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	condition := schema.field(builder, object, "condition")
	on_pass := schema.field(builder, object, "on_pass")
	if on_fail, present := schema.optional_field(builder, object, "on_fail"); present {
		return schema.push(builder, schema_flow_conditional.id, engine.node_operand(condition), engine.node_operand(on_pass), engine.node_operand(on_fail))
	}
	return schema.push(builder, schema_flow_conditional.id, engine.node_operand(condition), engine.node_operand(on_pass))
}

typecheck_flow_conditional :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count != 2 && node.count != 3 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	condition := engine.node_ref(operands[0]) or_return
	// .Any is accepted exactly as typecheck_boolean_children accepts it: an
	// author-legal condition may be a producer whose static type is only
	// known at run time (a bare context.get, say), and author-time
	// validation lets it through. resolve_boolean_operand re-checks the
	// resolved value and fails the run with .Type_Mismatch when it is not a
	// toggle, so rejecting .Any here would panic the compiler on a schema
	// the validator already accepted.
	if types[condition].kind != .Toggle && types[condition].kind != .Any {
		return .Type_Error
	}

	on_pass := engine.node_ref(operands[1]) or_return
	pass_type := types[on_pass]
	fail_type := engine.Type {
		kind = .Null,
	}
	if node.count == 3 {
		on_fail := engine.node_ref(operands[2]) or_return
		fail_type = types[on_fail]
	}
	types[index] = engine.join(pass_type, fail_type)
	return .None
}

resolve_flow_conditional :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	passed := engine.resolve_boolean_operand(running_engine, operands[0]) or_return
	if passed {
		return engine.resolve_operand(running_engine, operands[1])
	}
	if len(operands) < 3 {
		return nil, .None
	}
	return engine.resolve_operand(running_engine, operands[2])
}

verify_flow_conditional :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	// The output is the chosen branch's value, and that branch already
	// verified it.
	return engine.verify_output(result, .Any)
}
