package tests

// Context lifecycle: values are deep-copied in, replaced values are freed,
// destroy releases everything, and the callback frame stack answers
// "$callback" reads with parent hops.

import "core:mem"
import "core:testing"

import "../components"
import "../engine"

// Importing components registers the catalogs; nothing here calls it.
_ :: components

@(test)
context_stores_deep_copies :: proc(test: ^testing.T) {
	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)

	elements := make([]engine.Value, 2, context.temp_allocator)
	elements[0] = f64(1)
	elements[1] = "hello"
	engine.store(&run_context, "items", elements)

	stored, present := run_context.entries["items"]
	testing.expect(test, present, "stored key must be present")
	stored_elements := stored.([]engine.Value)
	testing.expect_value(test, stored_elements[1].(string), "hello")
}

@(test)
context_replaces_without_leaking :: proc(test: ^testing.T) {
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, context.allocator)
	defer mem.tracking_allocator_destroy(&tracker)

	{
		context.allocator = mem.tracking_allocator(&tracker)
		run_context := engine.make_context()
		engine.store(&run_context, "greeting", engine.Value("first"))
		engine.store(&run_context, "greeting", engine.Value("second"))
		testing.expect_value(test, run_context.entries["greeting"].(string), "second")
		engine.destroy_context(&run_context)
	}
	testing.expect_value(test, len(tracker.allocation_map), 0)
}

@(test)
type_name_of_names_every_variant :: proc(test: ^testing.T) {
	testing.expect_value(test, engine.type_name_of(nil), "null")
	testing.expect_value(test, engine.type_name_of(engine.Value(true)), "boolean")
	testing.expect_value(test, engine.type_name_of(engine.Value(f64(1))), "number")
	testing.expect_value(test, engine.type_name_of(engine.Value("x")), "string")
}

@(test)
lookup_callback_hops_parents :: proc(test: ^testing.T) {
	running_engine: engine.Engine
	defer delete(running_engine.frames)

	outer := []engine.Frame_Entry{{name = "element", value = f64(10)}}
	inner := []engine.Frame_Entry{{name = "element", value = f64(1)}}
	append(&running_engine.frames, outer)
	append(&running_engine.frames, inner)

	value, found := engine.lookup_callback(&running_engine, "$callback.element")
	testing.expect(test, found, "top frame must answer")
	testing.expect_value(test, value.(f64), 1)

	parent, parent_found := engine.lookup_callback(&running_engine, "$callback.parent.element")
	testing.expect(test, parent_found, "parent hop must answer")
	testing.expect_value(test, parent.(f64), 10)

	_, too_far := engine.lookup_callback(&running_engine, "$callback.parent.parent.element")
	testing.expect(test, !too_far, "hopping past the outermost frame must miss")

	_, unknown := engine.lookup_callback(&running_engine, "$callback.banana")
	testing.expect(test, !unknown, "a name the frame does not carry must miss")
}
