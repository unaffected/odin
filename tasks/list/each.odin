package list

// each — list: list task, callback: task — outputs a toggle: true iff
// every callback output is true. Every element is resolved — there is no
// early exit — so element-wise validate.rule callbacks collect a finding
// for every failing element, not just the first. Frames are pushed exactly
// like list.reduce (entries element and index — no accumulator). node.a =
// list, node.b = callback.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_list_each := schema.Schema {
	id          = .Each,
	name        = "list.each",
	description = "Whether every element's callback output is true; resolves every element, even after one fails.",
	input       = {
		{name = "list", description = "The list to check.", shape = .Task, produces = {kind = .List}},
		{name = "callback", description = "Resolved once per element; must output a toggle.", shape = .Task, produces = {kind = .Toggle}},
	},
	output      = {kind = .Toggle},
	validate    = validate_list_each,
	compile     = compile_list_each,
	typecheck   = typecheck_list_each,
	resolve     = resolve_list_each,
	verify      = verify_list_each,
	pure        = false, // the callback may touch context/effects — same reasoning as reduce
}

validate_list_each :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_each)
	return {type = {kind = .Toggle}}
}

compile_list_each :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	callback := schema.field(builder, object, "callback")
	return schema.push(builder, schema_list_each.id, engine.node_operand(list), engine.node_operand(callback))
}

typecheck_list_each :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	list := engine.node_ref(operands[0]) or_return
	callback := engine.node_ref(operands[1]) or_return
	if types[list].kind != .List && types[list].kind != .Any {
		return .Type_Error
	}
	if types[callback].kind != .Toggle && types[callback].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_list_each :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	list_value := engine.resolve_operand(running_engine, operands[0]) or_return
	elements, list_is_list := list_value.([]engine.Value)
	if !list_is_list {
		return nil, .Type_Mismatch
	}
	every_true := true
	for element, position in elements {
		frame := make([]engine.Frame_Entry, 2, context.temp_allocator)
		frame[0] = {name = "element", value = element}
		frame[1] = {name = "index", value = f64(position)}
		engine.push_frame(running_engine, frame)
		passed, callback_error := engine.resolve_boolean_operand(running_engine, operands[1])
		engine.pop_frame(running_engine)
		if callback_error != .None {
			return nil, callback_error
		}
		if !passed {
			every_true = false
		}
	}
	return every_true, .None
}

verify_list_each :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
