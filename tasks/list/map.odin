package list

// map — list: list task, callback: task — outputs a list: the callback's
// output for each element, in order. Exactly like list.reduce, the engine
// pushes a callback frame per element (entries element and index — no
// accumulator, since map does not fold) before resolving the callback; the
// frame pops before any return, so nested iterations stack cleanly and no
// error path leaks. node.a = list, node.b = callback.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_list_map := schema.Schema {
	id          = .Map,
	name        = "list.map",
	description = "Maps every element of a list through a callback.",
	input       = {
		{name = "list", description = "The list to map.", shape = .Task, produces = {kind = .List}},
		{name = "callback", description = "Resolved once per element; its output becomes the mapped element.", shape = .Task, produces = {kind = .Any}},
	},
	output      = {kind = .List},
	validate    = validate_list_map,
	compile     = compile_list_map,
	typecheck   = typecheck_list_map,
	resolve     = resolve_list_map,
	verify      = verify_list_map,
	pure        = false, // the callback may touch context/effects — same reasoning as reduce
}

validate_list_map :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_map)
	return {type = {kind = .List}}
}

compile_list_map :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	callback := schema.field(builder, object, "callback")
	return schema.push(builder, schema_list_map.id, engine.node_operand(list), engine.node_operand(callback))
}

typecheck_list_map :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	list := engine.node_ref(operands[0]) or_return
	_ = engine.node_ref(operands[1]) or_return
	if types[list].kind != .List && types[list].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .List}
	return .None
}

resolve_list_map :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	list_value := engine.resolve_operand(running_engine, operands[0]) or_return
	elements, list_is_list := list_value.([]engine.Value)
	if !list_is_list {
		return nil, .Type_Mismatch
	}
	mapped := make([]engine.Value, len(elements), context.temp_allocator)
	for element, position in elements {
		frame := make([]engine.Frame_Entry, 2, context.temp_allocator)
		frame[0] = {name = "element", value = element}
		frame[1] = {name = "index", value = f64(position)}
		engine.push_frame(running_engine, frame)
		callback_result, callback_error := engine.resolve_operand(running_engine, operands[1])
		engine.pop_frame(running_engine)
		if callback_error != .None {
			return nil, callback_error
		}
		mapped[position] = callback_result
	}
	return mapped, .None
}

verify_list_map :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .List)
}
