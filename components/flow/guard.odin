package flow

// guard — condition: toggle component, message: literal string — enforces
// a condition. True passes and outputs null, so a guard sits naturally as a
// sequence step; false fails the run with Guard_Failed, and the engine
// records the message for the host or CLI to report. This is the
// enforcement half of validation: predicates from the guard domain say
// whether, this component says or else. node.a is the condition node,
// node.b is the message string index.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_flow_guard := schema.Schema {
	id          = .Guard,
	name        = "guard",
	description = "Fails the run with the message when the condition is false.",
	input       = {
		{name = "condition", description = "The condition that must hold.", shape = .Component, produces = {kind = .Toggle}},
		{name = "message", description = "The message reported when the condition fails.", shape = .Text_Literal},
	},
	output      = {kind = .Null},
	validate    = validate_flow_guard,
	compile     = compile_flow_guard,
	typecheck   = typecheck_flow_guard,
	resolve     = resolve_flow_guard,
	verify      = verify_flow_guard,
	pure        = true,
}

validate_flow_guard :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_flow_guard)
	return {type = {kind = .Null}}
}

compile_flow_guard :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	condition := schema.field(builder, object, "condition")
	message := schema.text_of(object, "message")
	return schema.push(builder, schema_flow_guard.id, engine.node_operand(condition), engine.text_operand(schema.intern(builder, message)))
}

typecheck_flow_guard :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	condition := engine.node_ref(operands[0]) or_return
	if types[condition].kind != .Toggle {
		return .Type_Error
	}
	_ = engine.text_ref(operands[1]) or_return
	types[index] = {kind = .Null}
	return .None
}

resolve_flow_guard :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	message := engine.operand_text(running_engine, operands[1]) or_return
	passed := engine.resolve_boolean_operand(running_engine, operands[0]) or_return
	if !passed {
		running_engine.failed_guard_message = message
		return nil, .Guard_Failed
	}
	return nil, .None
}

verify_flow_guard :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
