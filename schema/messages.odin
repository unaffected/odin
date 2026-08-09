package schema

// Every sentence the compiler can say lives here, so the prose keeps one
// voice. Task and validation code never formats a message — it calls a
// constructor. Each message is a complete sentence naming the field and
// task involved.
//
// Every constructor also passes a machine-readable rule id and a
// map[string]string of the interpolatable pieces (raw, not the whole
// sentence) through to problem(), so a Problem carries both the rendered
// sentence and the structured data a caller can act on without parsing
// prose. Each constructor builds its parameters map on context.temp_allocator
// — problem() only clones out of it, it never takes ownership (see its doc
// comment) — so nothing here needs an explicit delete.

import "core:encoding/json"
import "core:fmt"
import "core:strings"

import "../engine"

report_invalid_json :: proc(report: ^Report, parse_error: json.Error) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["error"] = fmt.tprintf("%v", parse_error)
	problem(report, "$", "invalid_json", parameters, "The schema is not valid JSON: %v.", parse_error)
}

report_not_a_task :: proc(report: ^Report, path: string) {
	problem(report, path, "not_a_task", nil, "Expected a task object here.")
}

report_missing_type :: proc(report: ^Report, path: string) {
	problem(report, path, "missing_type", nil, "This task is missing its \"type\" field.")
}

report_type_not_text :: proc(report: ^Report, path: string) {
	problem(report, path, "type_not_text", nil, "The \"type\" field must be text.")
}

report_unknown_task :: proc(report: ^Report, path: string, name: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = name
	problem(report, path, "unknown_task", parameters, "Unknown task %q.", name)
}

report_unknown_field :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "unknown_field", parameters, "Unknown field %q on %q.", field, task)
}

report_missing_field :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "missing_field", parameters, "The %q field of %q is missing.", field, task)
}

report_field_not_toggle :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "field_not_toggle", parameters, "The %q field of %q must be true or false.", field, task)
}

report_field_not_number :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "field_not_number", parameters, "The %q field of %q must be a number.", field, task)
}

report_field_not_text :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "field_not_text", parameters, "The %q field of %q must be text.", field, task)
}

report_field_not_list :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "field_not_list", parameters, "The %q field of %q must be a list.", field, task)
}

report_field_not_dictionary :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "field_not_dictionary", parameters, "The %q field of %q must be a dictionary.", field, task)
}

report_empty_checks :: proc(report: ^Report, path: string, task: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	problem(report, path, "empty_checks", parameters, "The \"checks\" field of %q must have at least one rule.", task)
}

report_empty_fields :: proc(report: ^Report, path: string, task: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	problem(report, path, "empty_fields", parameters, "The \"fields\" field of %q must have at least one field.", task)
}

report_field_not_choice :: proc(report: ^Report, path: string, task: string, field: string, given: string, choices: []string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["given"] = given
	parameters["choices"] = quoted_choices(choices)
	problem(
		report,
		path,
		"field_not_choice",
		parameters,
		"The %q field of %q must be one of %s, not %q.",
		field,
		task,
		quoted_choices(choices),
		given,
	)
}

report_must_produce :: proc(
	report: ^Report,
	path: string,
	task: string,
	field: string,
	expected: engine.Type,
	child: string,
	actual: Produced,
) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["expected"] = type_phrase(expected)
	parameters["child"] = child
	parameters["actual"] = produced_phrase(actual)
	problem(
		report,
		path,
		"must_produce",
		parameters,
		"The %q field of %q must produce %s, but %q produces %s.",
		field,
		task,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_element_must_produce :: proc(
	report: ^Report,
	path: string,
	task: string,
	field: string,
	expected: engine.Type,
	child: string,
	actual: Produced,
) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["expected"] = type_phrase(expected)
	parameters["child"] = child
	parameters["actual"] = produced_phrase(actual)
	problem(
		report,
		path,
		"element_must_produce",
		parameters,
		"Every %q element of %q must produce %s, but this %q produces %s.",
		field,
		task,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_entry_must_produce :: proc(
	report: ^Report,
	path: string,
	task: string,
	field: string,
	expected: engine.Type,
	child: string,
	actual: Produced,
) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["expected"] = type_phrase(expected)
	parameters["child"] = child
	parameters["actual"] = produced_phrase(actual)
	problem(
		report,
		path,
		"entry_must_produce",
		parameters,
		"Every %q entry of %q must produce %s, but this %q produces %s.",
		field,
		task,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_invalid_pattern :: proc(report: ^Report, path: string, task: string, field: string, pattern: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["pattern"] = pattern
	problem(
		report,
		path,
		"invalid_pattern",
		parameters,
		"The %q field of %q is not a valid regular expression: %q.",
		field,
		task,
		pattern,
	)
}

report_not_measurable :: proc(report: ^Report, path: string, task: string, field: string, actual: engine.Type) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	parameters["actual"] = type_phrase(actual)
	problem(
		report,
		path,
		"not_measurable",
		parameters,
		"The %q field of %q must produce text, a list, or a dictionary, but this produces %s.",
		field,
		task,
		type_phrase(actual),
	)
}

report_collapse_failure :: proc(report: ^Report, error: engine.Run_Error) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["error"] = fmt.tprintf("%v", error)
	problem(
		report,
		"$",
		"collapse_failure",
		parameters,
		"A pure branch of this schema always fails when run (%v); a branch that deterministically fails should never ship.",
		error,
	)
}

report_invalid_verify_schema :: proc(report: ^Report, path: string, task: string, field: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["field"] = field
	problem(report, path, "invalid_verify_schema", parameters, "The %q field of %q is not a valid verification schema.", field, task)
}

report_reserved_key :: proc(report: ^Report, path: string, task: string, key: string) {
	parameters := make(map[string]string, context.temp_allocator)
	parameters["task"] = task
	parameters["key"] = key
	problem(
		report,
		path,
		"reserved_key",
		parameters,
		"The key %q of %q is reserved: keys beginning with \"$\" belong to the engine.",
		key,
		task,
	)
}

// --- shared phrasing ---

// Does NOT take ownership of parameters: it only clones entries out of it
// into report.allocator. The caller keeps the map — every report_*
// constructor above builds its parameters on context.temp_allocator, so
// none of them need an explicit delete either.
@(private)
problem :: proc(report: ^Report, path: string, rule: string, parameters: map[string]string, format: string, arguments: ..any) {
	cloned_parameters := make(map[string]string, allocator = report.allocator)
	for name, value in parameters {
		cloned_parameters[strings.clone(name, report.allocator)] = strings.clone(value, report.allocator)
	}
	append(
		&report.problems,
		Problem{
			path       = strings.clone(path, report.allocator),
			rule       = strings.clone(rule, report.allocator),
			parameters = cloned_parameters,
			message    = fmt.aprintf(format, ..arguments, allocator = report.allocator),
		},
	)
}

@(private)
type_phrase :: proc(type: engine.Type) -> string {
	switch type.kind {
	case .Null:
		return "null"
	case .Toggle:
		return "a toggle"
	case .Number:
		return "a number"
	case .Text:
		return "text"
	case .List:
		return "a list"
	case .Dictionary:
		return "a dictionary"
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
