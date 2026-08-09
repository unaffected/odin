package logic

// none — conditions: [toggle tasks] — true when no condition is true.
// Resolves every condition unconditionally — no early exit on the first
// true one — because a condition can be a validate.rule (or a composite
// built from one) whose resolve side-effects an engine finding; bailing
// early would silently drop findings from the conditions after it.
// Behavior-preserving for pure conditions.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_none := schema.Schema {
	id          = .None,
	name        = "logic.none",
	description = "Whether no condition is true; resolves every condition, even after one is true.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Task_List, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_logic_none,
	compile     = compile_logic_none,
	typecheck   = typecheck_logic_none,
	resolve     = resolve_logic_none,
	verify      = verify_logic_none,
	pure        = true,
}

validate_logic_none :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_none)
	return {type = {kind = .Toggle}}
}

compile_logic_none :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_logic_none.id, ..schema.list_field(builder, object, "conditions"))
}

typecheck_logic_none :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_logic_none :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	conditions := engine.operands(running_engine, node) or_return
	any_passed := false
	for condition in conditions {
		passed := engine.resolve_boolean_operand(running_engine, condition) or_return
		any_passed |= passed
	}
	return !any_passed, .None
}

verify_logic_none :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
