package flow

// conditional — condition: boolean component, on_pass: component,
// on_fail?: component — resolves the condition (node.a), then runs on_pass
// (node.b) or on_fail (node.c, NIL_INDEX when absent). Outputs the branch's
// value; its static type is the join of the branches — their type when they
// agree, Any only when they genuinely diverge.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_flow_conditional := schema.Schema {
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
	on_fail := schema.optional_field(builder, object, "on_fail")
	return schema.push(builder, {kind = schema_flow_conditional.id, a = condition, b = on_pass, c = on_fail})
}

typecheck_flow_conditional :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}

	if types[node.a].kind != .Boolean {
		return .Type_Error
	}
	
	pass_type := types[node.b]
	fail_type := engine.Type {
		kind = .Null,
	}
	if node.c != engine.NIL_INDEX {
		if node.c >= index {
			return .Invalid_Child
		}
		fail_type = types[node.c]
	}
	types[index] = engine.join(pass_type, fail_type)
	return .None
}

resolve_flow_conditional :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	passed := engine.resolve_boolean_operand(running_engine, node.a) or_return
	if passed {
		return engine.resolve(running_engine, node.b)
	}
	if node.c == engine.NIL_INDEX {
		return nil, .None
	}
	return engine.resolve(running_engine, node.c)
}

verify_flow_conditional :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	// The output is the chosen branch's value, and that branch already
	// verified it.
	return engine.verify_output(result, .Any)
}
