package value

// list — items: [components] — a literal list. Every item is itself a
// component, resolved in order; a plain JSON array is just the case where
// every item is a value. Its operands are one node ref per item. The
// list's element type is the join of what its items output —
// [number, sum] types as a list of numbers, not a list of anything.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_list := schema.Schema {
	id          = .List,
	name        = "list",
	description = "A literal list; each item is a component resolved in order.",
	input       = {{name = "items", description = "The components whose outputs become the elements.", shape = .Component_List, produces = {kind = .Any}}},
	output      = {kind = .List},
	validate    = validate_value_list,
	compile     = compile_value_list,
	typecheck   = typecheck_value_list,
	resolve     = resolve_value_list,
	verify      = verify_value_list,
	pure        = true,
}

validate_value_list :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_value_list)
	items := checked[0]
	if !items.present || items.produced.poisoned {
		return schema.POISONED
	}
	return {type = {kind = .List, items = join_of_elements(items.elements)}}
}

// The element type shared by every item, or nil (unknown) when the list is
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

compile_value_list :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_value_list.id, ..schema.list_field(builder, object, "items"))
}

typecheck_value_list :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	items: ^engine.Type
	for operand, position in engine.operands_of(program, node) {
		child := engine.node_ref(operand) or_return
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
	types[index] = {kind = .List, items = items}
	return .None
}

resolve_value_list :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	items := engine.operands(running_engine, node) or_return
	elements := make([]engine.Value, len(items), context.temp_allocator)
	for item, position in items {
		elements[position] = engine.resolve_operand(running_engine, item) or_return
	}
	return elements, .None
}

verify_value_list :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	elements, is_list := result.([]engine.Value)
	if !is_list {
		return .Invalid_Output
	}
	if len(elements) != int(node.count) {
		return .Invalid_Output
	}
	return .None
}
