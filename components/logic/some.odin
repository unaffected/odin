package logic

// some — conditions: [boolean components] — true when at least one condition
// is true. Short-circuits on the first true condition.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_some := schema.Schema {
	id          = .Some,
	name        = "some",
	description = "Whether at least one condition is true; stops at the first true one.",
	input       = {{name = "conditions", description = "The conditions to check.", shape = .Component_List, produces = {kind = .Boolean}}},
	output      = {kind = .Boolean},
	validate    = validate_logic_some,
	compile     = compile_logic_some,
	typecheck   = typecheck_logic_some,
	resolve     = resolve_logic_some,
	verify      = verify_logic_some,
	pure        = true,
	layout      = .Pool,
}

validate_logic_some :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_some)
	return {type = {kind = .Boolean}}
}

compile_logic_some :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	offset, count := schema.list_field(builder, object, "conditions")
	return schema.push(builder, {kind = schema_logic_some.id, a = offset, b = count})
}

typecheck_logic_some :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_boolean_children(program, node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_logic_some :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	conditions := engine.children_of(running_engine, node) or_return
	for condition in conditions {
		passed := engine.resolve_boolean_operand(running_engine, condition) or_return
		if passed {
			return true, .None
		}
	}
	return false, .None
}

verify_logic_some :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
