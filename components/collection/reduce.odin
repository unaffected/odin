package collection

// reduce — list: array component, initial: any component, callback:
// component — folds the list into one value. For each element the engine
// pushes a callback frame naming accumulator, element, and index, then
// resolves the callback, whose output becomes the next accumulator. The
// callback reads its frame through context_get ("$callback.accumulator",
// ".element", ".index" — and "$callback.parent..." for enclosing loops).
// The frame pops before any return, so nested reduces stack cleanly and
// no error path leaks. node.a = list, node.b = initial, node.c = callback.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_collection_reduce := schema.Schema {
	id          = .Reduce,
	name        = "reduce",
	description = "Folds a list into one value by resolving a callback per element.",
	input       = {
		{name = "list", description = "The list to fold.", shape = .Component, produces = {kind = .Array}},
		{name = "initial", description = "The starting accumulator.", shape = .Component, produces = {kind = .Any}},
		{name = "callback", description = "Resolved once per element; its output becomes the accumulator.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Any},
	validate    = validate_collection_reduce,
	compile     = compile_collection_reduce,
	typecheck   = typecheck_collection_reduce,
	resolve     = resolve_collection_reduce,
	verify      = verify_collection_reduce,
	pure        = false, // folding it needs a $callback-only analysis of the callback; later
	layout      = .Three,
}

validate_collection_reduce :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_collection_reduce)
	return {type = {kind = .Any}}
}

compile_collection_reduce :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	initial := schema.field(builder, object, "initial")
	callback := schema.field(builder, object, "callback")
	return schema.push(builder, {kind = schema_collection_reduce.id, a = list, b = initial, c = callback})
}

typecheck_collection_reduce :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .Array && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_reduce :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	list_value := engine.resolve(running_engine, node.a) or_return
	elements, list_is_array := list_value.([]engine.Value)
	if !list_is_array {
		return nil, .Type_Mismatch
	}
	accumulator := engine.resolve(running_engine, node.b) or_return
	for element, position in elements {
		frame := make([]engine.Frame_Entry, 3, context.temp_allocator)
		frame[0] = {name = "accumulator", value = accumulator}
		frame[1] = {name = "element", value = element}
		frame[2] = {name = "index", value = f64(position)}
		append(&running_engine.frames, frame)
		folded, callback_error := engine.resolve(running_engine, node.c)
		pop(&running_engine.frames)
		if callback_error != .None {
			return nil, callback_error
		}
		accumulator = folded
	}
	return accumulator, .None
}

verify_collection_reduce :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
