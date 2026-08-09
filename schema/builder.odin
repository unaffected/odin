package schema

// Builder accumulates the program — nodes, tagged operands, interned
// consts and strings — while emit walks a validated schema.

import "base:runtime"
import "core:strings"

import "../engine"

Builder :: struct {
	allocator:    runtime.Allocator,
	nodes:        [dynamic]engine.Node,
	operands:     [dynamic]u32,
	consts:       [dynamic]f64,
	strings:      [dynamic]string,
	string_index: map[string]u32,
	const_index:  map[u64]u32,

	// Provenance stamping: when recording is on, push() stamps every node
	// with the task name the author wrote and its document path.
	provenance:   [dynamic]Provenance, // parallel to nodes; empty when recording is off
	origin_task:  string,              // current authored task name (alias name pre-expansion)
	origin_path:  string,              // current authored document path
	bound_fields: []string,            // field names an in-progress alias bound (temp-lived); a synthesized literal for one of these keeps the alias's origin instead of its own
	record:       bool,
}

make_builder :: proc(allocator := context.allocator) -> Builder {
	return Builder {
		allocator    = allocator,
		nodes        = make([dynamic]engine.Node, allocator),
		operands     = make([dynamic]u32, allocator),
		consts       = make([dynamic]f64, allocator),
		strings      = make([dynamic]string, allocator),
		string_index = make(map[string]u32, context.temp_allocator),
		const_index  = make(map[u64]u32, context.temp_allocator),
	}
}

// Frees the builder's pools (the program views them only transiently —
// compile encodes and loads before the builder dies).
destroy_builder :: proc(builder: ^Builder) {
	for text in builder.strings {
		delete(text, builder.allocator)
	}
	delete(builder.strings)
	delete(builder.nodes)
	delete(builder.operands)
	delete(builder.consts)
	delete(builder.provenance)
	builder^ = {}
}

// Appends the operands as one contiguous pool block and pushes a node
// referencing them. Returns the new node's index.
push :: proc(builder: ^Builder, kind: engine.Kind, operands: ..u32) -> u32 {
	assert(len(operands) <= int(max(u16)), "a node holds at most 65535 operands")
	first := u32(len(builder.operands))
	append(&builder.operands, ..operands)
	append(&builder.nodes, engine.Node{kind = kind, count = u16(len(operands)), first = first})
	if builder.record {
		append(&builder.provenance, Provenance{task = builder.origin_task, path = builder.origin_path})
	}
	return u32(len(builder.nodes) - 1)
}

// Sets the node form flags of an already-pushed node. Only a task with
// more than one node form needs this (value.verify: static spec words
// versus a schema node ref); push leaves flags 0.
set_flags :: proc(builder: ^Builder, index: u32, flags: u8) {
	builder.nodes[index].flags = flags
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

// Deduplicating const-pool intern, keyed by exact bit pattern.
intern_const :: proc(builder: ^Builder, value: f64) -> u32 {
	bits := transmute(u64)value
	if index, interned := builder.const_index[bits]; interned {
		return index
	}
	index := u32(len(builder.consts))
	append(&builder.consts, value)
	builder.const_index[bits] = index
	return index
}

// The operand that reproduces a number at run time: an immediate when the
// value is a small non-negative integer, a const-pool ref otherwise.
number_operand :: proc(builder: ^Builder, value: f64) -> u32 {
	if value >= 0 && value < f64(engine.OPERAND_PAYLOAD_LIMIT) {
		whole := u32(value)
		if f64(whole) == value {
			return engine.immediate_operand(whole)
		}
	}
	return engine.const_operand(intern_const(builder, value))
}
