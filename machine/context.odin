package machine

// The run Context: shared, mutable, string-keyed state a program — or a
// middleware pipeline of programs — reads and writes through the context
// components. run_program gives every run a fresh context and destroys it
// afterward; a pipeline owner instead creates one Context, seeds it, runs
// several programs against it, and destroys it once at the end.
//
// Keys beginning with RESERVED_PREFIX belong to the machine. The
// CALLBACK_NAMESPACE is virtual: it is never stored here — reads resolve
// against the machine's callback frame stack (see lookup_callback).

import "base:runtime"
import "core:strings"

RESERVED_PREFIX :: "$"
CALLBACK_NAMESPACE :: "$callback"

Context :: struct {
	allocator: runtime.Allocator,
	entries:   map[string]Value,
}

make_context :: proc(allocator := context.allocator) -> Context {
	return {allocator = allocator, entries = make(map[string]Value, allocator = allocator)}
}

destroy_context :: proc(run_context: ^Context) {
	for name, value in run_context.entries {
		delete(name, run_context.allocator)
		destroy_value(value, run_context.allocator)
	}
	delete(run_context.entries)
	run_context^ = {}
}

// Stores a deep copy of value under key, replacing (and freeing) any
// previous value. The reserved-namespace check is the caller's job —
// context_set enforces it with a Run_Error; a host seeding a context may
// store what it likes.
store :: proc(run_context: ^Context, key: string, value: Value) {
	if previous, present := run_context.entries[key]; present {
		destroy_value(previous, run_context.allocator)
		run_context.entries[key] = clone_value(value, run_context.allocator)
		return
	}
	run_context.entries[strings.clone(key, run_context.allocator)] = clone_value(value, run_context.allocator)
}

// One callback invocation's named parameters. The component that pushes a
// frame decides what it contains — reduce names accumulator/element/index;
// a future map or filter names whatever it needs — and the machine never
// knows any name but "parent", which hops one frame outward. Entries are
// temp-allocated by the pushing component and popped on the way out, so
// nesting stacks and no path leaks a frame.
Frame_Entry :: struct {
	name:  string,
	value: Value,
}

Callback_Frame :: []Frame_Entry

// Resolves a "$callback.<name>" key against the frame stack: the top frame
// answers, and every ".parent" segment first hops one frame outward
// ("$callback.parent.element" is the enclosing loop's element). found is
// false outside any callback, past the outermost frame, or for a name the
// current frame does not carry.
lookup_callback :: proc(machine: ^Machine, key: string) -> (value: Value, found: bool) {
	if len(machine.frames) == 0 || !strings.has_prefix(key, CALLBACK_NAMESPACE) {
		return nil, false
	}
	rest := key[len(CALLBACK_NAMESPACE):]
	depth := len(machine.frames) - 1
	for strings.has_prefix(rest, ".parent") {
		rest = rest[len(".parent"):]
		depth -= 1
		if depth < 0 {
			return nil, false
		}
	}
	if len(rest) < 2 || rest[0] != '.' {
		return nil, false
	}
	name := rest[1:]
	for entry in machine.frames[depth] {
		if entry.name == name {
			return entry.value, true
		}
	}
	return nil, false
}
