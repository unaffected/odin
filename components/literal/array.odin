package literal

// array — items: [components] — a literal array. Every item is itself a
// component, resolved in order; a plain JSON array is just the case where
// every item is a literal. node.a is the child pool offset, node.b the item
// count. The array's element type is the join of what its items output —
// [number, sum] types as an array of numbers, not an array of anything.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_array := blueprint.Specification {
	id          = .Array,
	name        = "array",
	description = "A literal array; each item is a component resolved in order.",
	input       = {{name = "items", description = "The components whose outputs become the elements.", shape = .Component_List, produces = {kind = .Any}}},
	output      = {kind = .Array},
	validate    = validate_literal_array,
	compile     = compile_literal_array,
	typecheck   = typecheck_literal_array,
	resolve     = resolve_literal_array,
	verify      = verify_literal_array,
	pure        = true,
	layout      = .Pool,
}

validate_literal_array :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_literal_array)
	items := checked[0]
	if !items.present || items.produced.poisoned {
		return blueprint.POISONED
	}
	return {type = {kind = .Array, items = join_of_elements(items.elements)}}
}

// The element type shared by every item, or nil (unknown) when the array is
// empty or its items genuinely disagree. Any poisoned item poisons the join.
@(private = "file")
join_of_elements :: proc(elements: []blueprint.Produced) -> ^machine.Type {
	if len(elements) == 0 {
		return nil
	}
	joined := elements[0].type
	for element in elements {
		if element.poisoned {
			return nil
		}
		joined = machine.join(joined, element.type)
	}
	if joined.kind == .Any {
		return nil
	}
	return new_clone(joined, context.temp_allocator)
}

compile_literal_array :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	offset, count := blueprint.emit_list_field(builder, object, "items")
	return blueprint.push(builder, {kind = specification_literal_array.id, a = offset, b = count})
}

typecheck_literal_array :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if u64(node.a) + u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	items: ^machine.Type
	for child, position in program.children[node.a:node.a + node.b] {
		if child >= index {
			return .Invalid_Child
		}
		if position == 0 {
			items = new_clone(types[child], context.temp_allocator)
		} else if items != nil {
			joined := machine.join(items^, types[child])
			if joined.kind == .Any {
				items = nil
			} else {
				items^ = joined
			}
		}
	}
	types[index] = {kind = .Array, items = items}
	return .None
}

resolve_literal_array :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	items := machine.children_of(running_machine, node) or_return
	elements := make([]machine.Value, len(items), context.temp_allocator)
	for item, position in items {
		elements[position] = machine.resolve(running_machine, item) or_return
	}
	return elements, .None
}

verify_literal_array :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	elements, is_array := result.([]machine.Value)
	if !is_array {
		return .Invalid_Output
	}
	if u32(len(elements)) != node.b {
		return .Invalid_Output
	}
	return .None
}
