package schema

// Builder accumulates the program — nodes, child pool, interned strings —
// while emit walks a validated schema.

import "base:runtime"
import "core:strings"

import "../engine"

Builder :: struct {
	allocator:    runtime.Allocator,
	nodes:        [dynamic]engine.Node,
	children:     [dynamic]u32,
	strings:      [dynamic]string,
	string_index: map[string]u32,
}

push :: proc(builder: ^Builder, node: engine.Node) -> u32 {
	append(&builder.nodes, node)
	return u32(len(builder.nodes) - 1)
}

intern :: proc(builder: ^Builder, text: string) -> u32 {
	if index, interned := builder.string_index[text]; interned {
		return index
	}
	owned := strings.clone(text, builder.allocator)
	index := u32(len(builder.strings))
	append(&builder.strings, owned)
	builder.string_index[owned] = index
	return index
}
