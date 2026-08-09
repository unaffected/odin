package logic

// some — conditions: [toggle tasks] — true when at least one condition
// is true. Resolves every condition unconditionally — no early exit on the
// first true one — because a condition can be a validate.rule (or a
// composite built from one) whose resolve side-effects an engine finding;
// bailing early would silently drop findings from the conditions after
// it. Behavior-preserving for pure conditions.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_some := schema.Schema {
	id          = .Some,
	name        = "logic.some",
	description = "Whether at least one condition is true; resolves every condition, even after one is true.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Task_List, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_logic_some,
	compile     = compile_logic_some,
	typecheck   = typecheck_logic_some,
	resolve     = resolve_logic_some,
	verify      = verify_logic_some,
	pure        = true,
}

validate_logic_some :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_some)
	return {type = {kind = .Toggle}}
}

compile_logic_some :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_logic_some.id, ..schema.list_field(builder, object, "conditions"))
}

typecheck_logic_some :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_logic_some :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	conditions := engine.operands(running_engine, node) or_return
	any_passed := false
	for condition in conditions {
		passed := engine.resolve_boolean_operand(running_engine, condition) or_return
		any_passed |= passed
	}
	return any_passed, .None
}

verify_logic_some :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
