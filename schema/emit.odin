package schema

// Pass two of compilation. emit walks a schema that validation has already
// cleared and builds the program — nodes, child pool, interned strings. There
// are no error paths here: on a clean report every component is known, every
// field is present, and every shape is right.

import "core:encoding/json"
import "core:slice"

import "../engine"

emit :: proc(builder: ^Builder, value: json.Value) -> u32 {
	object := value.(json.Object)
	name := string(object["type"].(json.String))
	schema, _ := find(name)
	return schema.compile(builder, object)
}

// --- field readers for component compile procs ---

field :: proc(builder: ^Builder, object: json.Object, field: string) -> u32 {
	return emit(builder, object[field])
}

optional_field :: proc(builder: ^Builder, object: json.Object, field: string) -> u32 {
	value, present := object[field]
	if !present {
		return engine.NIL_INDEX
	}
	return emit(builder, value)
}

// Emits every element of an array field and appends their indices to the
// child pool as one contiguous block. Indices are gathered first because
// emitting an element may itself grow the pool.
list_field :: proc(builder: ^Builder, object: json.Object, field: string) -> (offset: u32, count: u32) {
	array := object[field].(json.Array)
	indices := make([dynamic]u32, 0, len(array), context.temp_allocator)
	for element in array {
		append(&indices, emit(builder, element))
	}
	offset = u32(len(builder.children))
	append(&builder.children, ..indices[:])
	return offset, u32(len(indices))
}

// Emits every entry of an object field and appends (key string index, child
// index) pairs to the child pool as one contiguous block. Entries are emitted
// in sorted key order so the same schema always compiles to the same
// bytes — JSON object iteration order is not deterministic.
map_field :: proc(builder: ^Builder, object: json.Object, field: string) -> (offset: u32, count: u32) {
	entry_map := object[field].(json.Object)
	names := make([dynamic]string, 0, len(entry_map), context.temp_allocator)
	for name in entry_map {
		append(&names, name)
	}
	slice.sort(names[:])
	pairs := make([dynamic]u32, 0, len(entry_map) * 2, context.temp_allocator)
	for name in names {
		child := emit(builder, entry_map[name])
		append(&pairs, intern(builder, name), child)
	}
	offset = u32(len(builder.children))
	append(&builder.children, ..pairs[:])
	return offset, u32(len(names))
}

boolean_of :: proc(object: json.Object, field: string) -> bool {
	value, is_boolean := object[field].(json.Boolean)
	return is_boolean && bool(value)
}

number_of :: proc(object: json.Object, field: string) -> f64 {
	#partial switch number in object[field] {
	case json.Float:
		return f64(number)
	case json.Integer:
		return f64(number)
	}
	return 0
}

string_of :: proc(object: json.Object, field: string) -> string {
	return string(object[field].(json.String))
}
