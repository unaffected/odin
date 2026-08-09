package engine

// One structured validation finding: locale-free data, no prose. Producers:
// runtime record validation (validate.rule), verify mismatches, author-time
// schema validation (schema.Problem embeds one), migration impact errors.
// The rendering layer (the schema/messages package) turns findings into
// sentences; this package never formats text.

import "core:strings"

Finding :: struct {
	path:       string,           // value path: "shipping.address", "items.2.quantity"
	rule:       string,           // rule id: "required", "min_length", "email"
	negated:    bool,             // produced under a not-wrapper; selects the negated template
	parameters: map[string]Value, // template parameters, e.g. {"min": 8}
}

// Appends a finding to the engine's bag, deep-cloning path, rule, and
// parameters into engine.findings_allocator (see that field's doc comment
// on Engine for how it gets pinned) so the finding outlives the call that
// produced it — typically resolved values living in context.temp_allocator.
//
// Does NOT take ownership of parameters: it only clones entries out of it.
// The caller keeps the map and is responsible for it — build it on
// context.temp_allocator (or delete it yourself); this call never frees it.
append_finding :: proc(engine: ^Engine, path: string, rule: string, negated: bool, parameters: map[string]Value) {
	if engine.findings_allocator.procedure == nil {
		engine.findings_allocator = context.allocator
	}
	if engine.findings == nil {
		engine.findings = make([dynamic]Finding, 0, engine.findings_allocator)
	}
	cloned_parameters := make(map[string]Value, allocator = engine.findings_allocator)
	for name, value in parameters {
		cloned_parameters[strings.clone(name, engine.findings_allocator)] = clone_value(value, engine.findings_allocator)
	}
	append(
		&engine.findings,
		Finding{
			path = strings.clone(path, engine.findings_allocator),
			rule = strings.clone(rule, engine.findings_allocator),
			negated = negated,
			parameters = cloned_parameters,
		},
	)
}

// Frees every finding in the bag — using engine.findings_allocator, the
// same pinned allocator append_finding cloned into — and empties it. Safe
// on an empty or never-appended-to (nil) bag.
destroy_findings :: proc(engine: ^Engine) {
	for finding in engine.findings {
		delete(finding.path, engine.findings_allocator)
		delete(finding.rule, engine.findings_allocator)
		for name, value in finding.parameters {
			delete(name, engine.findings_allocator)
			destroy_value(value, engine.findings_allocator)
		}
		delete(finding.parameters)
	}
	delete(engine.findings)
	engine.findings = nil
}
