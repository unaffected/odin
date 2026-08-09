package literal

// object — entries: {name: component, ...} — a literal object. Every entry
// value is itself a component; a plain JSON object is just the case where
// every entry is a literal. node.a is the child pool offset, node.b the
// entry count; the pool holds 2*b indices — key string index then child
// index, per entry, in sorted key order. The object's type carries the name
// and output type of every entry.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_object := blueprint.Specification {
	id          = .Object,
	name        = "object",
	description = "A literal object; each entry's value is a component.",
	input       = {{name = "entries", description = "The name-to-component entries whose outputs become the properties.", shape = .Component_Map, produces = {kind = .Any}}},
	output      = {kind = .Object},
	validate    = validate_literal_object,
	compile     = compile_literal_object,
	typecheck   = typecheck_literal_object,
	resolve     = resolve_literal_object,
	verify      = verify_literal_object,
	pure        = true,
	layout      = .Pair_Pool,
}

validate_literal_object :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_literal_object)
	entries := checked[0]
	if !entries.present || entries.produced.poisoned {
		return blueprint.POISONED
	}
	properties := make([]machine.Property, len(entries.entries), context.temp_allocator)
	for entry, position in entries.entries {
		type := entry.produced.poisoned ? machine.Type{kind = .Any} : entry.produced.type
		properties[position] = {name = entry.name, type = type}
	}
	return {type = {kind = .Object, properties = properties}}
}

compile_literal_object :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	offset, count := blueprint.emit_map_field(builder, object, "entries")
	return blueprint.push(builder, {kind = specification_literal_object.id, a = offset, b = count})
}

typecheck_literal_object :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if u64(node.a) + 2 * u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	properties := make([]machine.Property, node.b, context.temp_allocator)
	for position in 0 ..< node.b {
		name_index := program.children[node.a + 2 * position]
		child := program.children[node.a + 2 * position + 1]
		if name_index >= u32(len(program.strings)) {
			return .Invalid_String
		}
		if child >= index {
			return .Invalid_Child
		}
		properties[position] = {name = program.strings[name_index], type = types[child]}
	}
	types[index] = {kind = .Object, properties = properties}
	return .None
}

resolve_literal_object :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	pairs := machine.entries_of(running_machine, node) or_return
	entries := make(map[string]machine.Value, allocator = context.temp_allocator)
	for position in 0 ..< node.b {
		name_index := pairs[2 * position]
		child := pairs[2 * position + 1]
		if name_index >= u32(len(running_machine.program.strings)) {
			return nil, .Invalid_Node
		}
		name := running_machine.program.strings[name_index]
		entries[name] = machine.resolve(running_machine, child) or_return
	}
	return entries, .None
}

verify_literal_object :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	entries, is_object := result.(map[string]machine.Value)
	if !is_object {
		return .Invalid_Output
	}
	if u32(len(entries)) != node.b {
		return .Invalid_Output
	}
	return .None
}
