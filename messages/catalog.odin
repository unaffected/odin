package messages

// The built-in rule-default templates: the last layer of render's
// resolution order, registered into the package-global `defaults` map
// (declared in messages.odin). This file is the registration surface
// validator rules seed as they ship — Task 10 onward adds one entry per
// rule here as each rule lands. It starts empty: a finding for a rule with
// no entry here (and no field/application/catalog override either) renders
// through render's hardcoded fallback, "The {field} is invalid ({rule})."
//
// `defaults` (messages.odin) auto-allocates on first assignment — Odin
// grows a nil map in place — so registration is a run of direct
// assignments, one per rule, made at package init.

import "base:runtime"

@(init)
register_defaults :: proc "contextless" () {
	// Assigning into the package-global map allocates, which needs a
	// context; @(init) procs run without one, so establish the default.
	context = runtime.default_context()

	// value.verify — the rules engine/spec.odin appends (both check paths
	// produce these, identically).
	defaults["type"] = {
		message = "The {field} must be {expected}, but is {actual}.",
		negated = "The {field} must not be {expected}.",
	}
	defaults["required"] = {
		message = "The {field} is required.",
		negated = "The {field} must be absent.",
	}
	defaults["schema_invalid"] = {
		message = "The verification schema itself is not a valid schema.",
		negated = "The verification schema itself is not a valid schema.",
	}
}
