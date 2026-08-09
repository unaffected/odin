package blueprint

// Builder accumulates the program — nodes, child pool, interned strings —
// while emit walks a validated blueprint.

import "base:runtime"
import "core:strings"

import "../machine"

Builder :: struct {
	allocator:    runtime.Allocator,
	nodes:        [dynamic]machine.Node,
	children:     [dynamic]u32,
	strings:      [dynamic]string,
	string_index: map[string]u32,
}

push :: proc(builder: ^Builder, node: machine.Node) -> u32 {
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
