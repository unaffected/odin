package list

// contains_all — list: list task, values: list task — outputs a toggle:
// whether every element of values is deep-equal (equal_values) to some
// element of list. An empty values list is vacuously true. node.a = list,
// node.b = values.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_list_contains_all := schema.Schema {
	id          = .Contains_All,
	name        = "list.contains_all",
	description = "Whether the list contains every one of the given values (deep equality); vacuously true for an empty values list.",
	input       = {
		{name = "list", description = "The list to search.", shape = .Task, produces = {kind = .List}},
		{name = "values", description = "The values that must all be present.", shape = .Task, produces = {kind = .List}},
	},
	output      = {kind = .Toggle},
	validate    = validate_list_contains_all,
	compile     = compile_list_contains_all,
	typecheck   = typecheck_list_contains_all,
	resolve     = resolve_list_contains_all,
	verify      = verify_list_contains_all,
	pure        = true,
}

validate_list_contains_all :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_contains_all)
	return {type = {kind = .Toggle}}
}

compile_list_contains_all :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	values := schema.field(builder, object, "values")
	return schema.push(builder, schema_list_contains_all.id, engine.node_operand(list), engine.node_operand(values))
}

typecheck_list_contains_all :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	list := engine.node_ref(operands[0]) or_return
	values := engine.node_ref(operands[1]) or_return
	if types[list].kind != .List && types[list].kind != .Any {
		return .Type_Error
	}
	if types[values].kind != .List && types[values].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_list_contains_all :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	list_value := engine.resolve_operand(running_engine, operands[0]) or_return
	elements, list_is_list := list_value.([]engine.Value)
	if !list_is_list {
		return nil, .Type_Mismatch
	}
	values_value := engine.resolve_operand(running_engine, operands[1]) or_return
	needles, values_is_list := values_value.([]engine.Value)
	if !values_is_list {
		return nil, .Type_Mismatch
	}
	for needle in needles {
		found := false
		for element in elements {
			if engine.equal_values(needle, element) {
				found = true
				break
			}
		}
		if !found {
			return false, .None
		}
	}
	return true, .None
}

verify_list_contains_all :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
