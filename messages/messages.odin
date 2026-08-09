package messages

// Findings are locale-free data (engine.Finding: path, rule, negated,
// parameters); this package is the rendering layer that turns one finding
// into a complete, human-readable sentence.
//
// Resolution order for a finding's template — highest priority first:
//   1. field override      (Options.field_overrides["path/rule"])
//   2. application override (Options.application_overrides["rule"])
//   3. locale catalog       (a Catalog in Options.catalogs matching Options.locale)
//   4. rule default         (messages.defaults["rule"] — the package-global
//                            registration surface; messages/catalog.odin
//                            seeds it, Task 10+ grows it per validator rule)
//
// Every layer's Template carries both a message (the ordinary form) and a
// negated form (spoken when the finding came from under a not-wrapper).
// negated selection happens independently per layer: a negated finding
// asks each layer, in priority order, for its .negated text. A layer that
// exists but whose .negated is the empty string does NOT fall back to that
// SAME layer's .message — it is treated as "this layer has nothing to say"
// and resolution falls through to the next layer's .negated. (Symmetric
// behavior applies to non-negated findings and .message, for consistency.)
// If no layer says anything, resolution reaches the hardcoded fallback:
//   "The {field} is invalid ({rule})."

import "../engine"
import "core:slice"
import "core:strconv"
import "core:strings"

Template :: struct {
	message: string, // "The {field} must be at least {min} characters."
	negated: string, // "The {field} must not be at least {min} characters."
}

Catalog :: struct {
	locale:    string,              // "en", "pt-BR", ...
	templates: map[string]Template, // rule id -> template
}

Options :: struct {
	locale:                string,
	labels:                map[string]string,   // path -> human label ("delivery address")
	field_overrides:       map[string]Template, // "path/rule" key (join with '/') -> template
	application_overrides: map[string]Template, // rule id -> template
	catalogs:              []Catalog,            // locale catalogs, searched by Options.locale
}

// The built-in default templates, registered per rule id. This is the
// registration surface later tasks grow: messages/catalog.odin seeds it at
// package init, and Task 10+ adds one entry per validator rule as those
// rules ship. Tests are free to mutate it directly — it is the last resort
// of the resolution order, so a test that sets messages.defaults["x"] is
// simply supplying the rule default for "x".
defaults: map[string]Template

// Builds the "path/rule" key field_overrides is keyed by.
field_override_key :: proc(path: string, rule: string, allocator := context.allocator) -> string {
	return strings.concatenate({path, "/", rule}, allocator)
}

// The hardcoded last-resort sentence when no layer has anything to say for
// this finding's rule, in either its message or negated form.
fallback_template :: "The {field} is invalid ({rule})."

// Selects the template text for one layer given whether the finding is
// negated: negated picks .negated, otherwise .message. Empty means "this
// layer has nothing to say" — the caller falls through to the next layer.
select_form :: proc(template: Template, negated: bool) -> string {
	return negated ? template.negated : template.message
}

// Walks the four-layer resolution order and returns the first non-empty
// template text, or ("", false) if every layer is silent.
resolve_template :: proc(finding: engine.Finding, options: Options) -> (text: string, found: bool) {
	// 1. field override
	if len(options.field_overrides) > 0 {
		key := field_override_key(finding.path, finding.rule, context.temp_allocator)
		if template, ok := options.field_overrides[key]; ok {
			if text := select_form(template, finding.negated); text != "" {
				return text, true
			}
		}
	}

	// 2. application override
	if template, ok := options.application_overrides[finding.rule]; ok {
		if text := select_form(template, finding.negated); text != "" {
			return text, true
		}
	}

	// 3. locale catalog
	for catalog in options.catalogs {
		if catalog.locale != options.locale {
			continue
		}
		if template, ok := catalog.templates[finding.rule]; ok {
			if text := select_form(template, finding.negated); text != "" {
				return text, true
			}
		}
	}

	// 4. rule default
	if template, ok := defaults[finding.rule]; ok {
		if text := select_form(template, finding.negated); text != "" {
			return text, true
		}
	}

	return "", false
}

// Renders one number the way template parameters expect: bare — "8", not
// "8.000" — and without the scientific notation core:fmt's %v resorts to
// for large magnitudes. Whole values print with zero decimal places;
// everything else prints with the shortest exact decimal representation.
format_number :: proc(value: f64, allocator := context.allocator) -> string {
	buffer: [64]byte
	rendered: string
	magnitude := value < 0 ? -value : value
	// int(value) is undefined above int64 range, and 'f' formatting of a
	// huge value would overflow the 64-byte buffer — only take the
	// whole-number fast path within a range both handle safely; beyond it,
	// fall back to 'g' (scientific/general) formatting.
	if magnitude < 1e15 {
		if value == f64(int(value)) {
			rendered = strconv.write_float(buffer[:], value, 'f', 0, 64)
		} else {
			rendered = strconv.write_float(buffer[:], value, 'f', -1, 64)
		}
	} else {
		rendered = strconv.write_float(buffer[:], value, 'g', -1, 64)
	}
	rendered = strings.trim_prefix(rendered, "+")
	return strings.clone(rendered, allocator)
}

// Renders one engine.Value the way template parameters expect:
//   - numbers: bare, via format_number.
//   - text: bare, unquoted.
//   - toggles: "true" / "false".
//   - null (nil): "null".
//   - lists: elements rendered by this same proc, comma-joined.
//   - dictionaries: not expected as template parameters, but rendered
//     deterministically if one shows up — "{key: value, key2: value2}",
//     entries sorted by key (core:slice) so output never varies run to run.
format_parameter :: proc(value: engine.Value, allocator := context.allocator) -> string {
	if value == nil {
		return strings.clone("null", allocator)
	}
	switch typed in value {
	case bool:
		return strings.clone(typed ? "true" : "false", allocator)
	case f64:
		return format_number(typed, allocator)
	case string:
		return strings.clone(typed, allocator)
	case []engine.Value:
		return format_list(typed, allocator)
	case map[string]engine.Value:
		return format_dictionary(typed, allocator)
	}
	return strings.clone("null", allocator)
}

format_list :: proc(elements: []engine.Value, allocator := context.allocator) -> string {
	builder := strings.builder_make(context.temp_allocator)
	for element, position in elements {
		if position > 0 {
			strings.write_string(&builder, ", ")
		}
		rendered := format_parameter(element, context.temp_allocator)
		strings.write_string(&builder, rendered)
	}
	return strings.clone(strings.to_string(builder), allocator)
}

format_dictionary :: proc(entries: map[string]engine.Value, allocator := context.allocator) -> string {
	names := make([dynamic]string, context.temp_allocator)
	for name in entries {
		append(&names, name)
	}
	slice.sort(names[:])

	builder := strings.builder_make(context.temp_allocator)
	strings.write_string(&builder, "{")
	for name, position in names {
		if position > 0 {
			strings.write_string(&builder, ", ")
		}
		strings.write_string(&builder, name)
		strings.write_string(&builder, ": ")
		strings.write_string(&builder, format_parameter(entries[name], context.temp_allocator))
	}
	strings.write_string(&builder, "}")
	return strings.clone(strings.to_string(builder), allocator)
}

// The {field} label for a finding: options.labels[finding.path] if
// registered, otherwise the path itself.
field_label :: proc(finding: engine.Finding, options: Options) -> string {
	if label, ok := options.labels[finding.path]; ok {
		return label
	}
	return finding.path
}

// Expands every {name} placeholder in template_text: {field} interpolates
// field_label(finding, options); {rule} interpolates finding.rule; every
// other {name} interpolates finding.parameters[name] via format_parameter.
// An unrecognized {name} — one matching no built-in and no parameter —
// renders literally as "{name}". A '{' with no matching '}' before the end
// of the string (or before the next '{') renders literally too. This never
// panics on malformed template text.
interpolate :: proc(template_text: string, finding: engine.Finding, options: Options, allocator := context.allocator) -> string {
	builder := strings.builder_make(context.temp_allocator)
	field := field_label(finding, options)

	text := template_text
	for len(text) > 0 {
		open := strings.index_byte(text, '{')
		if open < 0 {
			strings.write_string(&builder, text)
			break
		}
		strings.write_string(&builder, text[:open])
		rest := text[open + 1:]
		close := strings.index_byte(rest, '}')
		if close < 0 {
			// Unmatched '{': render literally and stop scanning further.
			strings.write_byte(&builder, '{')
			strings.write_string(&builder, rest)
			break
		}
		name := rest[:close]
		switch name {
		case "field":
			strings.write_string(&builder, field)
		case "rule":
			strings.write_string(&builder, finding.rule)
		case:
			if value, ok := finding.parameters[name]; ok {
				rendered := format_parameter(value, context.temp_allocator)
				strings.write_string(&builder, rendered)
			} else {
				strings.write_byte(&builder, '{')
				strings.write_string(&builder, name)
				strings.write_byte(&builder, '}')
			}
		}
		text = rest[close + 1:]
	}

	return strings.clone(strings.to_string(builder), allocator)
}

// Renders one finding to a complete sentence in the given allocator,
// resolving its template per the four-layer order documented above and
// falling back to fallback_template when no layer has anything to say.
render :: proc(finding: engine.Finding, options: Options, allocator := context.allocator) -> string {
	template_text, found := resolve_template(finding, options)
	if !found {
		template_text = fallback_template
	}
	return interpolate(template_text, finding, options, allocator)
}
