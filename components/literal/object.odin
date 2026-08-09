package literal

// object — entries: {name: component, ...} — a literal object. Every entry
// value is itself a component; a plain JSON object is just the case where
// every entry is a literal. node.a is the child pool offset, node.b the
// entry count; the pool holds 2*b indices — key string index then child
// index, per entry, in sorted key order. The object's type carries the name
// and output type of every entry.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_literal_object := schema.Schema {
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

validate_literal_object :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_literal_object)
	entries := checked[0]
	if !entries.present || entries.produced.poisoned {
		return schema.POISONED
	}
	properties := make([]engine.Property, len(entries.entries), context.temp_allocator)
	for entry, position in entries.entries {
		type := entry.produced.poisoned ? engine.Type{kind = .Any} : entry.produced.type
		properties[position] = {name = entry.name, type = type}
	}
	return {type = {kind = .Object, properties = properties}}
}

compile_literal_object :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	offset, count := schema.map_field(builder, object, "entries")
	return schema.push(builder, {kind = schema_literal_object.id, a = offset, b = count})
}

typecheck_literal_object :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if u64(node.a) + 2 * u64(node.b) > u64(len(program.children)) {
		return .Invalid_List
	}
	properties := make([]engine.Property, node.b, context.temp_allocator)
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

resolve_literal_object :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	pairs := engine.entries_of(running_engine, node) or_return
	entries := make(map[string]engine.Value, allocator = context.temp_allocator)
	for position in 0 ..< node.b {
		name_index := pairs[2 * position]
		child := pairs[2 * position + 1]
		if name_index >= u32(len(running_engine.program.strings)) {
			return nil, .Invalid_Node
		}
		name := running_engine.program.strings[name_index]
		entries[name] = engine.resolve(running_engine, child) or_return
	}
	return entries, .None
}

verify_literal_object :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	entries, is_object := result.(map[string]engine.Value)
	if !is_object {
		return .Invalid_Output
	}
	if u32(len(entries)) != node.b {
		return .Invalid_Output
	}
	return .None
}
