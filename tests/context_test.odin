package tests

// Context lifecycle: values are deep-copied in, replaced values are freed,
// destroy releases everything, and the callback frame stack answers
// "$callback" reads with parent hops.

import "core:mem"
import "core:testing"

import "../components"
import "../machine"

// Importing components registers the catalogs; nothing here calls it.
_ :: components

@(test)
context_stores_deep_copies :: proc(test: ^testing.T) {
	run_context := machine.make_context()
	defer machine.destroy_context(&run_context)

	elements := make([]machine.Value, 2, context.temp_allocator)
	elements[0] = f64(1)
	elements[1] = "hello"
	machine.store(&run_context, "items", elements)

	stored, present := run_context.entries["items"]
	testing.expect(test, present, "stored key must be present")
	stored_elements := stored.([]machine.Value)
	testing.expect_value(test, stored_elements[1].(string), "hello")
}

@(test)
context_replaces_without_leaking :: proc(test: ^testing.T) {
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, context.allocator)
	defer mem.tracking_allocator_destroy(&tracker)

	{
		context.allocator = mem.tracking_allocator(&tracker)
		run_context := machine.make_context()
		machine.store(&run_context, "greeting", machine.Value("first"))
		machine.store(&run_context, "greeting", machine.Value("second"))
		testing.expect_value(test, run_context.entries["greeting"].(string), "second")
		machine.destroy_context(&run_context)
	}
	testing.expect_value(test, len(tracker.allocation_map), 0)
}

@(test)
type_name_of_names_every_variant :: proc(test: ^testing.T) {
	testing.expect_value(test, machine.type_name_of(nil), "null")
	testing.expect_value(test, machine.type_name_of(machine.Value(true)), "boolean")
	testing.expect_value(test, machine.type_name_of(machine.Value(f64(1))), "number")
	testing.expect_value(test, machine.type_name_of(machine.Value("x")), "string")
}

@(test)
lookup_callback_hops_parents :: proc(test: ^testing.T) {
	running_machine: machine.Machine
	defer delete(running_machine.frames)

	outer := []machine.Frame_Entry{{name = "element", value = f64(10)}}
	inner := []machine.Frame_Entry{{name = "element", value = f64(1)}}
	append(&running_machine.frames, outer)
	append(&running_machine.frames, inner)

	value, found := machine.lookup_callback(&running_machine, "$callback.element")
	testing.expect(test, found, "top frame must answer")
	testing.expect_value(test, value.(f64), 1)

	parent, parent_found := machine.lookup_callback(&running_machine, "$callback.parent.element")
	testing.expect(test, parent_found, "parent hop must answer")
	testing.expect_value(test, parent.(f64), 10)

	_, too_far := machine.lookup_callback(&running_machine, "$callback.parent.parent.element")
	testing.expect(test, !too_far, "hopping past the outermost frame must miss")

	_, unknown := machine.lookup_callback(&running_machine, "$callback.banana")
	testing.expect(test, !unknown, "a name the frame does not carry must miss")
}
