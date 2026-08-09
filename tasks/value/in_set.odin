package value

// in_set — value: any task, set: list task — outputs a toggle: whether
// value is deep-equal (equal_values) to some element of set. Argument
// roles differ from list.contains_all/any (needle, haystack rather than
// haystack, needles), so this is a distinct kernel primitive, not an
// alias of them. node.a = value, node.b = set.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_in_set := schema.Schema {
	id          = .In_Set,
	name        = "value.in_set",
	description = "Whether the value is deep-equal to some element of the set.",
	input       = {
		{name = "value", description = "The value to look for.", shape = .Task, produces = {kind = .Any}},
		{name = "set", description = "The list checked for membership.", shape = .Task, produces = {kind = .List}},
	},
	output      = {kind = .Toggle},
	validate    = validate_value_in_set,
	compile     = compile_value_in_set,
	typecheck   = typecheck_value_in_set,
	resolve     = resolve_value_in_set,
	verify      = verify_value_in_set,
	pure        = true,
}

validate_value_in_set :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_in_set)
	return {type = {kind = .Toggle}}
}

compile_value_in_set :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	set := schema.field(builder, object, "set")
	return schema.push(builder, schema_value_in_set.id, engine.node_operand(value), engine.node_operand(set))
}

typecheck_value_in_set :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	_ = engine.node_ref(operands[0]) or_return
	set := engine.node_ref(operands[1]) or_return
	if types[set].kind != .List && types[set].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_in_set :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	set_value := engine.resolve_operand(running_engine, operands[1]) or_return
	elements, set_is_list := set_value.([]engine.Value)
	if !set_is_list {
		return nil, .Type_Mismatch
	}
	for element in elements {
		if engine.equal_values(value, element) {
			return true, .None
		}
	}
	return false, .None
}

verify_value_in_set :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
