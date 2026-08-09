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

	// Task 15a — the validator catalog: aliases and composites over
	// text.matches, text.checksum, and the other kernels. Rule id is the
	// short validator name (the task name with its "text." prefix
	// stripped).
	defaults["uuid"] = {
		message = "The {field} must be a valid UUID.",
		negated = "The {field} must not be a UUID.",
	}
	defaults["slug"] = {
		message = "The {field} must be a valid slug.",
		negated = "The {field} must not be a slug.",
	}
	defaults["hex_color"] = {
		message = "The {field} must be a valid hex color.",
		negated = "The {field} must not be a hex color.",
	}
	defaults["semantic_version"] = {
		message = "The {field} must be a valid semantic version.",
		negated = "The {field} must not be a semantic version.",
	}
	defaults["mac_address"] = {
		message = "The {field} must be a valid MAC address.",
		negated = "The {field} must not be a MAC address.",
	}
	defaults["email"] = {
		message = "The {field} must be a valid email address.",
		negated = "The {field} must not be an email address.",
	}
	defaults["tld"] = {
		message = "The {field} must be a valid top-level domain.",
		negated = "The {field} must not be a top-level domain.",
	}
	defaults["ip_v4"] = {
		message = "The {field} must be a valid IPv4 address.",
		negated = "The {field} must not be an IPv4 address.",
	}
	defaults["ip_v6"] = {
		message = "The {field} must be a valid IPv6 address.",
		negated = "The {field} must not be an IPv6 address.",
	}
	defaults["ip"] = {
		message = "The {field} must be a valid IP address.",
		negated = "The {field} must not be an IP address.",
	}
	defaults["url"] = {
		message = "The {field} must be a valid URL.",
		negated = "The {field} must not be a URL.",
	}
	defaults["domain"] = {
		message = "The {field} must be a valid domain name.",
		negated = "The {field} must not be a domain name.",
	}
	defaults["credit_card"] = {
		message = "The {field} must be a valid credit card number.",
		negated = "The {field} must not be a credit card number.",
	}
	defaults["iban"] = {
		message = "The {field} must be a valid IBAN.",
		negated = "The {field} must not be an IBAN.",
	}
	defaults["isbn"] = {
		message = "The {field} must be a valid ISBN.",
		negated = "The {field} must not be an ISBN.",
	}
	defaults["imei"] = {
		message = "The {field} must be a valid IMEI.",
		negated = "The {field} must not be an IMEI.",
	}
	defaults["phone"] = {
		message = "The {field} must be a valid phone number.",
		negated = "The {field} must not be a phone number.",
	}
	defaults["postal_code"] = {
		message = "The {field} must be a valid postal code.",
		negated = "The {field} must not be a postal code.",
	}
	defaults["json"] = {
		message = "The {field} must be valid JSON.",
		negated = "The {field} must not be valid JSON.",
	}
	defaults["country_code"] = {
		message = "The {field} must be a valid country code.",
		negated = "The {field} must not be a country code.",
	}
	defaults["currency_code"] = {
		message = "The {field} must be a valid currency code.",
		negated = "The {field} must not be a currency code.",
	}
	defaults["language_code"] = {
		message = "The {field} must be a valid language code.",
		negated = "The {field} must not be a language code.",
	}
	defaults["subdivision_code"] = {
		message = "The {field} must be a valid subdivision code.",
		negated = "The {field} must not be a subdivision code.",
	}

	// Task 15b — national document-number validators: digit-shape
	// composites over text.checksum's cpf/cnpj/bsn/pesel/nip/nif
	// algorithms.
	defaults["cpf"] = {
		message = "The {field} must be a valid CPF number.",
		negated = "The {field} must not be a CPF number.",
	}
	defaults["cnpj"] = {
		message = "The {field} must be a valid CNPJ number.",
		negated = "The {field} must not be a CNPJ number.",
	}
	defaults["bsn"] = {
		message = "The {field} must be a valid BSN.",
		negated = "The {field} must not be a BSN.",
	}
	defaults["pesel"] = {
		message = "The {field} must be a valid PESEL number.",
		negated = "The {field} must not be a PESEL number.",
	}
	defaults["nip"] = {
		message = "The {field} must be a valid NIP number.",
		negated = "The {field} must not be a NIP number.",
	}
	defaults["nif"] = {
		message = "The {field} must be a valid NIF number.",
		negated = "The {field} must not be a NIF number.",
	}

	// Task 16 — the disposition table's gap-filling aliases and composite:
	// bic, roman_numeral, time, yes, no, ip_cidr (aliases_validators.odin),
	// control/graphical (charset classes), not_blank (composite).
	defaults["bic"] = {
		message = "The {field} must be a valid BIC.",
		negated = "The {field} must not be a BIC.",
	}
	defaults["roman_numeral"] = {
		message = "The {field} must be a valid Roman numeral.",
		negated = "The {field} must not be a Roman numeral.",
	}
	defaults["time"] = {
		message = "The {field} must be a valid time.",
		negated = "The {field} must not be a time.",
	}
	defaults["yes"] = {
		message = "The {field} must be an affirmative word.",
		negated = "The {field} must not be an affirmative word.",
	}
	defaults["no"] = {
		message = "The {field} must be a negative word.",
		negated = "The {field} must not be a negative word.",
	}
	defaults["ip_cidr"] = {
		message = "The {field} must be a valid IPv4 CIDR range.",
		negated = "The {field} must not be an IPv4 CIDR range.",
	}
	defaults["control"] = {
		message = "The {field} must be entirely control characters.",
		negated = "The {field} must not be entirely control characters.",
	}
	defaults["graphical"] = {
		message = "The {field} must be entirely graphical characters.",
		negated = "The {field} must not be entirely graphical characters.",
	}
	defaults["not_blank"] = {
		message = "The {field} must not be blank.",
		negated = "The {field} must be blank.",
	}

	// Task 17 — service-backed validators: batched record-service checks
	// (validate.service's rule field) and the two host-backed predicates.
	defaults["exists"] = {
		message = "The {field} must reference an existing record.",
		negated = "The {field} must not reference an existing record.",
	}
	defaults["unique"] = {
		message = "The {field} must be unique.",
		negated = "The {field} must not be unique.",
	}
	defaults["references"] = {
		message = "The {field} must reference an existing record.",
		negated = "The {field} must not reference an existing record.",
	}
	defaults["dns_resolves"] = {
		message = "The {field} must resolve in DNS.",
		negated = "The {field} must not resolve in DNS.",
	}
	defaults["reachable"] = {
		message = "The {field} must be reachable.",
		negated = "The {field} must not be reachable.",
	}

	// The two numeric-bound rules every authoring surface emits, over
	// guard.greater_or_equal and guard.less_or_equal. Their parameter names
	// are the bound itself ({min}, {max}), which is what the authored
	// parameters dictionary carries — see docs/resource-rules-contract.md's
	// worked example. Without these two entries a bound finding rendered
	// through the hardcoded fallback, "The {field} is invalid ({rule}).",
	// which tells the reader nothing about the bound it broke.
	defaults["min"] = {
		message = "The {field} must be at least {min}.",
		negated = "The {field} must be less than {min}.",
	}
	defaults["max"] = {
		message = "The {field} must be at most {max}.",
		negated = "The {field} must be more than {max}.",
	}
}
