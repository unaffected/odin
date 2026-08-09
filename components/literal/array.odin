package literal

// array — items: [components] — a literal array. Every item is itself a
// component, resolved in order; a plain JSON array is just the case where
// every item is a literal. node.a is the child pool offset, node.b the item
// count. The array's element type is the join of what its items output —
// [number, sum] types as an array of numbers, not an array of anything.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_array := schema.Schema {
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

validate_literal_array :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_literal_array)
	items := checked[0]
	if !items.present || items.produced.poisoned {
		return schema.POISONED
	}
	return {type = {kind = .Array, items = join_of_elements(items.elements)}}
}

// The element type shared by every item, or nil (unknown) when the array is
// empty or its items genuinely disagree. Any poisoned item poisons the join.
@(private = "file")
join_of_elements :: proc(elements: []schema.Produced) -> ^engine.Type {
	if len(elements) == 0 {
		return nil
	}
	joined := elements[0].type
	for element in elements {
		if element.poisoned {
			return nil
		}
		joined = engine.join(joined, element.type)
	}
	if joined.kind == .Any {
		return nil
	}
	return new_clone(joined, context.temp_allocator)
}

compile_literal_array :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	offset, count := schema.list_field(builder, object, "items")
	return schema.push(builder, {kind = schema_literal_array.id, a = offset, b = count})
}

typecheck_literal_array :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if u64(node.a) + u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	items: ^engine.Type
	for child, position in program.children[node.a:node.a + node.b] {
		if child >= index {
			return .Invalid_Child
		}
		if position == 0 {
			items = new_clone(types[child], context.temp_allocator)
		} else if items != nil {
			joined := engine.join(items^, types[child])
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

resolve_literal_array :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	items := engine.children_of(running_engine, node) or_return
	elements := make([]engine.Value, len(items), context.temp_allocator)
	for item, position in items {
		elements[position] = engine.resolve(running_engine, item) or_return
	}
	return elements, .None
}

verify_literal_array :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	elements, is_array := result.([]engine.Value)
	if !is_array {
		return .Invalid_Output
	}
	if u32(len(elements)) != node.b {
		return .Invalid_Output
	}
	return .None
}
