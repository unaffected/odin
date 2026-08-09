package blueprint

// Every sentence the compiler can say lives here, so the prose keeps one
// voice. Component and validation code never formats a message — it calls a
// constructor. Each message is a complete sentence naming the field and
// component involved.

import "core:encoding/json"
import "core:fmt"
import "core:strings"

import "../machine"

report_invalid_json :: proc(report: ^Report, parse_error: json.Error) {
	problem(report, "$", "The blueprint is not valid JSON: %v.", parse_error)
}

report_not_a_component :: proc(report: ^Report, path: string) {
	problem(report, path, "Expected a component object here.")
}

report_missing_type :: proc(report: ^Report, path: string) {
	problem(report, path, "This component is missing its \"type\" field.")
}

report_type_not_text :: proc(report: ^Report, path: string) {
	problem(report, path, "The \"type\" field must be a string.")
}

report_unknown_component :: proc(report: ^Report, path: string, name: string) {
	problem(report, path, "Unknown component %q.", name)
}

report_unknown_field :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "Unknown field %q on %q.", field, component)
}

report_missing_field :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q is missing.", field, component)
}

report_field_not_boolean :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q must be true or false.", field, component)
}

report_field_not_number :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q must be a number.", field, component)
}

report_field_not_string :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q must be a string.", field, component)
}

report_field_not_array :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q must be an array.", field, component)
}

report_field_not_object :: proc(report: ^Report, path: string, component: string, field: string) {
	problem(report, path, "The %q field of %q must be an object.", field, component)
}

report_field_not_choice :: proc(report: ^Report, path: string, component: string, field: string, given: string, choices: []string) {
	problem(report, path, "The %q field of %q must be one of %s, not %q.", field, component, quoted_choices(choices), given)
}

report_must_produce :: proc(
	report: ^Report,
	path: string,
	component: string,
	field: string,
	expected: machine.Type,
	child: string,
	actual: Produced,
) {
	problem(
		report,
		path,
		"The %q field of %q must produce %s, but %q produces %s.",
		field,
		component,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_element_must_produce :: proc(
	report: ^Report,
	path: string,
	component: string,
	field: string,
	expected: machine.Type,
	child: string,
	actual: Produced,
) {
	problem(
		report,
		path,
		"Every %q element of %q must produce %s, but this %q produces %s.",
		field,
		component,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_entry_must_produce :: proc(
	report: ^Report,
	path: string,
	component: string,
	field: string,
	expected: machine.Type,
	child: string,
	actual: Produced,
) {
	problem(
		report,
		path,
		"Every %q entry of %q must produce %s, but this %q produces %s.",
		field,
		component,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_invalid_pattern :: proc(report: ^Report, path: string, component: string, field: string, pattern: string) {
	problem(report, path, "The %q field of %q is not a valid regular expression: %q.", field, component, pattern)
}

report_not_measurable :: proc(report: ^Report, path: string, component: string, field: string, actual: machine.Type) {
	problem(report, path, "The %q field of %q must produce a string, an array, or an object, but this produces %s.", field, component, type_phrase(actual))
}

report_collapse_failure :: proc(report: ^Report, error: machine.Run_Error) {
	problem(report, "$", "A pure branch of this blueprint always fails when run (%v); a branch that deterministically fails should never ship.", error)
}

report_reserved_key :: proc(report: ^Report, path: string, component: string, key: string) {
	problem(report, path, "The key %q of %q is reserved: keys beginning with \"$\" belong to the machine.", key, component)
}

// --- shared phrasing ---

@(private)
problem :: proc(report: ^Report, path: string, format: string, arguments: ..any) {
	append(
		&report.problems,
		Problem{
			path    = strings.clone(path, report.allocator),
			message = fmt.aprintf(format, ..arguments, allocator = report.allocator),
		},
	)
}

@(private)
type_phrase :: proc(type: machine.Type) -> string {
	switch type.kind {
	case .Null:
		return "null"
	case .Boolean:
		return "a boolean"
	case .Number:
		return "a number"
	case .String:
		return "a string"
	case .Array:
		return "an array"
	case .Object:
		return "an object"
	case .Any:
		return "any value"
	}
	return "?"
}

@(private)
produced_phrase :: proc(produced: Produced) -> string {
	if produced.poisoned {
		return "?"
	}
	if produced.type.kind == .Any {
		return "a mixed value"
	}
	return type_phrase(produced.type)
}

// `"debug", "info", "warning" or "error"`
@(private)
quoted_choices :: proc(choices: []string) -> string {
	builder := strings.builder_make(context.temp_allocator)
	for choice, position in choices {
		if position > 0 {
			strings.write_string(&builder, position == len(choices) - 1 ? " or " : ", ")
		}
		fmt.sbprintf(&builder, "%q", choice)
	}
	return strings.to_string(builder)
}
