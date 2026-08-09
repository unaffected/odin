package logic

// all — conditions: [toggle tasks] — true when every condition is
// true. Resolves every condition unconditionally — no early exit on the
// first false one — because a condition can be a validate.rule (or a
// composite built from one) whose resolve side-effects an engine finding;
// bailing early would silently drop every finding after the first
// failure. Behavior-preserving for pure conditions, which was the only
// case that mattered before validate.rule existed.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_all := schema.Schema {
	id          = .All,
	name        = "logic.all",
	description = "Whether every condition is true; resolves every condition, even after one is false.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Task_List, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_logic_all,
	compile     = compile_logic_all,
	typecheck   = typecheck_logic_all,
	resolve     = resolve_logic_all,
	verify      = verify_logic_all,
	pure        = true,
}

validate_logic_all :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_all)
	return {type = {kind = .Toggle}}
}

compile_logic_all :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_logic_all.id, ..schema.list_field(builder, object, "conditions"))
}

typecheck_logic_all :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_logic_all :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	conditions := engine.operands(running_engine, node) or_return
	all_passed := true
	for condition in conditions {
		passed := engine.resolve_boolean_operand(running_engine, condition) or_return
		all_passed &= passed
	}
	return all_passed, .None
}

verify_logic_all :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
