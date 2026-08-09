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

// Appends a finding to the engine's bag, deep-cloning path and parameters so
// they outlive the call that produced them (typically resolved values living
// in context.temp_allocator). The clone — and the bag's own storage — uses
// context.allocator as it stands at the moment of the call. Every append_finding
// call for a given Engine is expected to run under the same allocator (an
// Odin dynamic array already allocates lazily against context.allocator on
// its first append, so this falls out of that default rather than requiring
// a dedicated allocator field on Engine).
//
// Takes ownership of parameters: it clones every entry into the bag and
// deletes the map the caller passed in, so a caller building a one-off
// literal for this call (as tests do) doesn't have to free it separately.
append_finding :: proc(engine: ^Engine, path: string, rule: string, negated: bool, parameters: map[string]Value) {
	cloned_parameters := make(map[string]Value, len(parameters))
	for name, value in parameters {
		cloned_parameters[strings.clone(name)] = clone_value(value)
	}
	delete(parameters)
	append(&engine.findings, Finding{path = strings.clone(path), rule = strings.clone(rule), negated = negated, parameters = cloned_parameters})
}

// Frees every finding in the bag and empties it. Safe on an empty or
// never-appended-to (nil) bag.
destroy_findings :: proc(engine: ^Engine) {
	for finding in engine.findings {
		delete(finding.path)
		delete(finding.rule)
		for name, value in finding.parameters {
			delete(name)
			destroy_value(value)
		}
		delete(finding.parameters)
	}
	delete(engine.findings)
	engine.findings = nil
}
