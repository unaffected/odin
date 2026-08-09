package list

// contains_any — list: list task, values: list task — outputs a toggle:
// whether at least one element of values is deep-equal (equal_values) to
// some element of list. An empty values list is vacuously false. node.a =
// list, node.b = values.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_list_contains_any := schema.Schema {
	id          = .Contains_Any,
	name        = "list.contains_any",
	description = "Whether the list contains at least one of the given values (deep equality); vacuously false for an empty values list.",
	input       = {
		{name = "list", description = "The list to search.", shape = .Task, produces = {kind = .List}},
		{name = "values", description = "The values checked for membership.", shape = .Task, produces = {kind = .List}},
	},
	output      = {kind = .Toggle},
	validate    = validate_list_contains_any,
	compile     = compile_list_contains_any,
	typecheck   = typecheck_list_contains_any,
	resolve     = resolve_list_contains_any,
	verify      = verify_list_contains_any,
	pure        = true,
}

validate_list_contains_any :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_contains_any)
	return {type = {kind = .Toggle}}
}

compile_list_contains_any :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	values := schema.field(builder, object, "values")
	return schema.push(builder, schema_list_contains_any.id, engine.node_operand(list), engine.node_operand(values))
}

typecheck_list_contains_any :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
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

resolve_list_contains_any :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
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
		for element in elements {
			if engine.equal_values(needle, element) {
				return true, .None
			}
		}
	}
	return false, .None
}

verify_list_contains_any :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
