package logic

// all — conditions: [boolean components] — true when every condition is
// true. Short-circuits on the first false condition.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_all := schema.Schema {
	id          = .All,
	name        = "all",
	description = "Whether every condition is true; stops at the first false one.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Component_List, produces = {kind = .Boolean}}},
	output      = {kind = .Boolean},
	validate    = validate_logic_all,
	compile     = compile_logic_all,
	typecheck   = typecheck_logic_all,
	resolve     = resolve_logic_all,
	verify      = verify_logic_all,
	pure        = true,
	layout      = .Pool,
}

validate_logic_all :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_all)
	return {type = {kind = .Boolean}}
}

compile_logic_all :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	offset, count := schema.list_field(builder, object, "conditions")
	return schema.push(builder, {kind = schema_logic_all.id, a = offset, b = count})
}

typecheck_logic_all :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_logic_all :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	conditions := engine.children_of(running_engine, node) or_return
	for condition in conditions {
		passed := engine.resolve_boolean_operand(running_engine, condition) or_return
		if !passed {
			return false, .None
		}
	}
	return true, .None
}

verify_logic_all :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
