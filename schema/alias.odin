package schema

// Partial-application aliases: a task declared as another task with inputs
// pre-bound. Declarations are data — no compile procs. The alias's spec
// (narrowed input, output) derives from the target plus bindings; expansion
// happens in validate/emit dispatch, so compilation erases aliases
// completely and the collapse pass folds the bound literals.
//
// Hard rule: an alias binds and narrows, never modifies. Rebinding a field
// bound earlier in the chain is refused at registration.
//
// Known limitation: deep problems found by the concrete task's validate (a
// field's child producing the wrong type, a bad regex in an author-supplied
// field) phrase their message with the concrete task's name, not the
// authored alias's. Paths are always exact. Run-time attribution (Task 6,
// provenance) always names the authored alias.

import "core:encoding/json"

import "../engine"

Bound :: union {
	bool,
	f64,
	string,
}

Binding :: struct {
	field: string,
	value: Bound,
}

Alias :: struct {
	name:        string, // dotted id, e.g. "number.is_number"
	description: string,
	target:      string, // a task name or another alias name
	bindings:    []Binding,
	narrow:      []Narrowed_Field, // optional spec-level narrowing of unbound fields
}

Narrowed_Field :: struct {
	field:    string,
	produces: engine.Type,
}

// Resolved at registration: the concrete task at the end of the chain plus
// every binding along it (inner bindings first; rebinding is refused).
Resolved_Alias :: struct {
	alias:    Alias,
	concrete: Schema,
	bindings: []Binding,
	input:    []Field, // the derived (narrowed) input spec: concrete input minus bound fields, narrow applied
}

aliases: []Alias // set by the tasks package
resolved_aliases: map[string]Resolved_Alias // built by resolve_aliases

find_alias :: proc(name: string) -> (resolved: Resolved_Alias, known: bool) {
	resolved, known = resolved_aliases[name]
	return
}

resolve_aliases :: proc() {
	resolved_aliases = make(map[string]Resolved_Alias)
	for alias in aliases {
		chain_bindings := make([dynamic]Binding)
		append(&chain_bindings, ..alias.bindings)
		target_name := alias.target
		concrete: Schema
		for {
			if task, is_task := find(target_name); is_task {
				concrete = task
				break
			}
			next_hop := false
			for candidate in aliases {
				if candidate.name == target_name {
					for binding in candidate.bindings {
						for earlier in chain_bindings {
							assert(earlier.field != binding.field, "an alias may not rebind a field its chain already binds")
						}
						append(&chain_bindings, binding)
					}
					target_name = candidate.target
					next_hop = true
					break
				}
			}
			assert(next_hop, "alias target is neither a task nor an alias")
		}
		// Every bound field must exist on the concrete task with a bindable shape.
		for binding in chain_bindings {
			position := -1
			for field, index in concrete.input {
				if field.name == binding.field {
					position = index
				}
			}
			assert(position >= 0, "alias binds a field the target does not declare")
		}
		// Derived input: concrete input minus bound fields, narrow applied.
		derived := make([dynamic]Field)
		outer: for field in concrete.input {
			for binding in chain_bindings {
				if binding.field == field.name {
					continue outer
				}
			}
			narrowed := field
			for narrow in alias.narrow {
				if narrow.field == field.name {
					narrowed.produces = narrow.produces
				}
			}
			append(&derived, narrowed)
		}
		resolved_aliases[alias.name] = {
			alias    = alias,
			concrete = concrete,
			bindings = chain_bindings[:],
			input    = derived[:],
		}
	}
}

// The merged object the concrete task validates and compiles: the authored
// fields plus every bound field as a JSON literal, retyped to the concrete
// task. Built in the temp allocator.
merge_alias :: proc(resolved: Resolved_Alias, object: json.Object) -> json.Object {
	merged := make(json.Object, allocator = context.temp_allocator)
	for key, value in object {
		if key == "type" {
			continue
		}
		merged[key] = value
	}
	merged["type"] = json.String(resolved.concrete.name)
	for binding in resolved.bindings {
		field: Field
		for candidate in resolved.concrete.input {
			if candidate.name == binding.field {
				field = candidate
			}
		}
		merged[binding.field] = bound_json(field, binding.value)
	}
	return merged
}

// A bound literal in the shape the concrete field expects. Literal shapes
// bind directly; a Task-shaped field binds as the equivalent value.* task.
@(private = "file")
bound_json :: proc(field: Field, value: Bound) -> json.Value {
	switch literal in value {
	case bool:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.toggle")
			object["value"] = json.Boolean(literal)
			return object
		}
		return json.Boolean(literal)
	case f64:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.number")
			object["value"] = json.Float(literal)
			return object
		}
		return json.Float(literal)
	case string:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.text")
			object["value"] = json.String(literal)
			return object
		}
		return json.String(literal)
	}
	return nil
}

// Validation for an alias node: check the authored fields against the
// derived (narrowed) spec — so unknown-field and missing-field problems
// name the alias — then, on a clean surface, delegate the merged object to
// the concrete task's validate for the deep checks and the produced type.
validate_alias :: proc(report: ^Report, object: json.Object, path: string, resolved: Resolved_Alias) -> Produced {
	surface := Schema {
		name  = resolved.alias.name,
		input = resolved.input,
	}
	before := len(report.problems)
	// Surface pass: unknown fields (including attempts to author a bound
	// field) and missing required fields only — deep validation is the
	// concrete task's job, run once on the merged object.
	outer: for key in object {
		if key == "type" {
			continue
		}
		for field in surface.input {
			if key == field.name {
				continue outer
			}
		}
		report_unknown_field(report, path, surface.name, key)
	}
	for field in surface.input {
		if field.requirement == .Required {
			if _, present := object[field.name]; !present {
				report_missing_field(report, path, surface.name, field.name)
			}
		}
	}
	if len(report.problems) != before {
		return POISONED
	}
	merged := merge_alias(resolved, object)
	return resolved.concrete.validate(report, merged, path)
}
