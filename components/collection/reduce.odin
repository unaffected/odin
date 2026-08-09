package collection

// reduce — list: array component, initial: any component, callback:
// component — folds the list into one value. For each element the machine
// pushes a callback frame naming accumulator, element, and index, then
// resolves the callback, whose output becomes the next accumulator. The
// callback reads its frame through context_get ("$callback.accumulator",
// ".element", ".index" — and "$callback.parent..." for enclosing loops).
// The frame pops before any return, so nested reduces stack cleanly and
// no error path leaks. node.a = list, node.b = initial, node.c = callback.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_collection_reduce := blueprint.Specification {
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

validate_collection_reduce :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_collection_reduce)
	return {type = {kind = .Any}}
}

compile_collection_reduce :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	list := blueprint.emit_field(builder, object, "list")
	initial := blueprint.emit_field(builder, object, "initial")
	callback := blueprint.emit_field(builder, object, "callback")
	return blueprint.push(builder, {kind = specification_collection_reduce.id, a = list, b = initial, c = callback})
}

typecheck_collection_reduce :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .Array && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_reduce :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	list_value := machine.resolve(running_machine, node.a) or_return
	elements, list_is_array := list_value.([]machine.Value)
	if !list_is_array {
		return nil, .Type_Mismatch
	}
	accumulator := machine.resolve(running_machine, node.b) or_return
	for element, position in elements {
		frame := make([]machine.Frame_Entry, 3, context.temp_allocator)
		frame[0] = {name = "accumulator", value = accumulator}
		frame[1] = {name = "element", value = element}
		frame[2] = {name = "index", value = f64(position)}
		append(&running_machine.frames, frame)
		folded, callback_error := machine.resolve(running_machine, node.c)
		pop(&running_machine.frames)
		if callback_error != .None {
			return nil, callback_error
		}
		accumulator = folded
	}
	return accumulator, .None
}

verify_collection_reduce :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
