package schema

// Pass two of compilation. emit walks a schema that validation has already
// cleared and builds the program — nodes, tagged operands, interned consts
// and strings. There are no error paths here: on a clean report every
// task is known, every field is present, and every shape is right.

import "core:encoding/json"
import "core:fmt"
import "core:slice"

import "../engine"

emit :: proc(builder: ^Builder, value: json.Value, path := "$") -> u32 {
	object := value.(json.Object)
	name := string(object["type"].(json.String))
	saved_task, saved_path := builder.origin_task, builder.origin_path
	builder.origin_task, builder.origin_path = name, path
	defer {builder.origin_task, builder.origin_path = saved_task, saved_path}
	if resolved, is_alias := find_alias(name); is_alias {
		merged := merge_alias(resolved, object)
		return resolved.concrete.compile(builder, merged)
	}
	schema, _ := find(name)
	return schema.compile(builder, object)
}

// --- field readers for task compile procs ---

field :: proc(builder: ^Builder, object: json.Object, field: string) -> u32 {
	child_path := fmt.tprintf("%s.%s", builder.origin_path, field)
	return emit(builder, object[field], child_path)
}

optional_field :: proc(builder: ^Builder, object: json.Object, field: string) -> (index: u32, present: bool) {
	value, has_field := object[field]
	if !has_field {
		return 0, false
	}
	child_path := fmt.tprintf("%s.%s", builder.origin_path, field)
	return emit(builder, value, child_path), true
}

// Emits every element of a list field and returns ready node-ref operand
// words, gathered in the temp allocator.
list_field :: proc(builder: ^Builder, object: json.Object, field: string) -> []u32 {
	array := object[field].(json.Array)
	operand_words := make([dynamic]u32, 0, len(array), context.temp_allocator)
	for element, position in array {
		child_path := fmt.tprintf("%s.%s[%d]", builder.origin_path, field, position)
		append(&operand_words, engine.node_operand(emit(builder, element, child_path)))
	}
	return operand_words[:]
}

// Emits every entry of a dictionary field and returns ready operand words:
// (text ref key, node ref child) per entry, gathered in the temp
// allocator. Entries are emitted in sorted key order so the same schema
// always compiles to the same bytes — JSON object iteration order is not
// deterministic.
map_field :: proc(builder: ^Builder, object: json.Object, field: string) -> []u32 {
	entry_map := object[field].(json.Object)
	names := make([dynamic]string, 0, len(entry_map), context.temp_allocator)
	for name in entry_map {
		append(&names, name)
	}
	slice.sort(names[:])
	pairs := make([dynamic]u32, 0, len(entry_map) * 2, context.temp_allocator)
	for name in names {
		child_path := fmt.tprintf("%s.%s.%s", builder.origin_path, field, name)
		child := emit(builder, entry_map[name], child_path)
		append(&pairs, engine.text_operand(intern(builder, name)), engine.node_operand(child))
	}
	return pairs[:]
}

toggle_of :: proc(object: json.Object, field: string) -> bool {
	value, is_toggle := object[field].(json.Boolean)
	return is_toggle && bool(value)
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

text_of :: proc(object: json.Object, field: string) -> string {
	return string(object[field].(json.String))
}
