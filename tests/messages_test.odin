package tests

import "base:runtime"
import "core:testing"
import "../engine"
import "../messages"

// odin test runs @(test) procs across a thread pool, and messages.defaults
// is a package global that render() reads on every call. Odin's map is not
// safe for concurrent read/write, so these tests must never mutate it
// while another test could be reading it. Rather than have every test
// insert-then-delete "min_length" (which both leaks the map's backing
// storage under delete_key alone, and — proven empirically — races other
// tests' render() calls under odin test's parallel runner even with
// delete(map) added), the rule default this file needs is seeded exactly
// once, before any test runs, via this contextless @(init) proc. No test
// below writes to messages.defaults at all, so there is nothing to leak
// and nothing to race.
@(init)
seed_min_length_default :: proc "contextless" () {
	context = runtime.default_context()
	messages.defaults["min_length"] = {
		message = "The {field} must be at least {min} characters.",
		negated = "The {field} must be shorter than {min} characters.",
	}
}

make_finding :: proc(path, rule: string, negated := false) -> engine.Finding {
	parameters := make(map[string]engine.Value, context.temp_allocator)
	parameters["min"] = engine.Value(f64(8))
	return engine.Finding{path = path, rule = rule, negated = negated, parameters = parameters}
}

@(test)
test_render_resolution_order :: proc(t: ^testing.T) {
	finding := make_finding("shipping.address_line_1", "min_length")

	labels := make(map[string]string, context.temp_allocator)
	labels["shipping.address_line_1"] = "delivery address"

	catalog_templates := make(map[string]messages.Template, context.temp_allocator)
	catalog_templates["min_length"] = {
		message = "Catalog says {field} needs {min}.",
		negated = "Catalog negated.",
	}
	catalogs := make([dynamic]messages.Catalog, context.temp_allocator)
	append(&catalogs, messages.Catalog{locale = "en", templates = catalog_templates})

	options := messages.Options {
		labels   = labels,
		catalogs = catalogs[:],
		locale   = "en",
	}

	// 4th: rule default — seeded once at package init (see
	// seed_min_length_default above); this test only reads it.

	// locale catalog beats default:
	rendered := messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "Catalog says delivery address needs 8.")

	// application override beats catalog:
	application_overrides := make(map[string]messages.Template, context.temp_allocator)
	application_overrides["min_length"] = {message = "App says {field}.", negated = ""}
	options.application_overrides = application_overrides
	rendered = messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "App says delivery address.")

	// field override beats everything:
	field_overrides := make(map[string]messages.Template, context.temp_allocator)
	field_overrides["shipping.address_line_1/min_length"] = {message = "Field override {min}.", negated = ""}
	options.field_overrides = field_overrides
	rendered = messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "Field override 8.")
}

@(test)
test_render_negated_and_fallbacks :: proc(t: ^testing.T) {
	// Rule default's negated form, seeded at package init, is exactly
	// "The {field} must be shorter than {min} characters." — asserted here.
	finding := make_finding("code", "min_length", true)
	rendered := messages.render(finding, messages.Options{}, context.temp_allocator)
	testing.expect_value(t, rendered, "The code must be shorter than 8 characters.")

	unknown := engine.Finding{path = "x", rule = "no_such_rule"}
	rendered = messages.render(unknown, messages.Options{}, context.temp_allocator)
	testing.expect_value(t, rendered, "The x is invalid (no_such_rule).")
}

// Proves the layered-negated fallthrough: a negated finding whose field
// override exists but has an EMPTY negated template does not stop there —
// it falls through to the next layer's negated template (the application
// override's), not back to the field override's own (non-negated) message.
@(test)
test_render_negated_falls_through_empty_layers :: proc(t: ^testing.T) {
	finding := make_finding("code", "min_length", true)

	field_overrides := make(map[string]messages.Template, context.temp_allocator)
	field_overrides["code/min_length"] = {message = "Field says {field}.", negated = ""}

	application_overrides := make(map[string]messages.Template, context.temp_allocator)
	application_overrides["min_length"] = {message = "App says {field}.", negated = "App negated {field}."}

	options := messages.Options {
		field_overrides       = field_overrides,
		application_overrides = application_overrides,
	}

	rendered := messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "App negated code.")
}
