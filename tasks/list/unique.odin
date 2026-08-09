package list

// unique — list: list task — outputs a toggle: whether no two elements
// are deep-equal (equal_values). O(n^2) — the kernel favors clarity over
// asymptotics; lists needing better belong to a future index-backed task.
// node.a = list.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_list_unique := schema.Schema {
	id          = .Unique,
	name        = "list.unique",
	description = "Whether no two elements of the list are deep-equal.",
	input       = {{name = "list", description = "The list to check.", shape = .Task, produces = {kind = .List}}},
	output      = {kind = .Toggle},
	validate    = validate_list_unique,
	compile     = compile_list_unique,
	typecheck   = typecheck_list_unique,
	resolve     = resolve_list_unique,
	verify      = verify_list_unique,
	pure        = true,
}

validate_list_unique :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_unique)
	return {type = {kind = .Toggle}}
}

compile_list_unique :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	return schema.push(builder, schema_list_unique.id, engine.node_operand(list))
}

typecheck_list_unique :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 1) or_return
	list := engine.node_ref(operands[0]) or_return
	if types[list].kind != .List && types[list].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_list_unique :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	list_value := engine.resolve_operand(running_engine, operands[0]) or_return
	elements, list_is_list := list_value.([]engine.Value)
	if !list_is_list {
		return nil, .Type_Mismatch
	}
	for left in 0 ..< len(elements) {
		for right in left + 1 ..< len(elements) {
			if engine.equal_values(elements[left], elements[right]) {
				return false, .None
			}
		}
	}
	return true, .None
}

verify_list_unique :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
