#+feature dynamic-literals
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
// prose.

import "core:encoding/json"
import "core:fmt"
import "core:strings"

import "../engine"

report_invalid_json :: proc(report: ^Report, parse_error: json.Error) {
	problem(report, "$", "invalid_json", {"error" = fmt.tprintf("%v", parse_error)}, "The schema is not valid JSON: %v.", parse_error)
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
	problem(report, path, "unknown_task", {"task" = name}, "Unknown task %q.", name)
}

report_unknown_field :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "unknown_field", {"task" = task, "field" = field}, "Unknown field %q on %q.", field, task)
}

report_missing_field :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "missing_field", {"task" = task, "field" = field}, "The %q field of %q is missing.", field, task)
}

report_field_not_toggle :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "field_not_toggle", {"task" = task, "field" = field}, "The %q field of %q must be true or false.", field, task)
}

report_field_not_number :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "field_not_number", {"task" = task, "field" = field}, "The %q field of %q must be a number.", field, task)
}

report_field_not_text :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "field_not_text", {"task" = task, "field" = field}, "The %q field of %q must be text.", field, task)
}

report_field_not_list :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "field_not_list", {"task" = task, "field" = field}, "The %q field of %q must be a list.", field, task)
}

report_field_not_dictionary :: proc(report: ^Report, path: string, task: string, field: string) {
	problem(report, path, "field_not_dictionary", {"task" = task, "field" = field}, "The %q field of %q must be a dictionary.", field, task)
}

report_field_not_choice :: proc(report: ^Report, path: string, task: string, field: string, given: string, choices: []string) {
	problem(
		report,
		path,
		"field_not_choice",
		{"task" = task, "field" = field, "given" = given, "choices" = quoted_choices(choices)},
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
	problem(
		report,
		path,
		"must_produce",
		{"task" = task, "field" = field, "expected" = type_phrase(expected), "child" = child, "actual" = produced_phrase(actual)},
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
	problem(
		report,
		path,
		"element_must_produce",
		{"task" = task, "field" = field, "expected" = type_phrase(expected), "child" = child, "actual" = produced_phrase(actual)},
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
	problem(
		report,
		path,
		"entry_must_produce",
		{"task" = task, "field" = field, "expected" = type_phrase(expected), "child" = child, "actual" = produced_phrase(actual)},
		"Every %q entry of %q must produce %s, but this %q produces %s.",
		field,
		task,
		type_phrase(expected),
		child,
		produced_phrase(actual),
	)
}

report_invalid_pattern :: proc(report: ^Report, path: string, task: string, field: string, pattern: string) {
	problem(
		report,
		path,
		"invalid_pattern",
		{"task" = task, "field" = field, "pattern" = pattern},
		"The %q field of %q is not a valid regular expression: %q.",
		field,
		task,
		pattern,
	)
}

report_not_measurable :: proc(report: ^Report, path: string, task: string, field: string, actual: engine.Type) {
	problem(
		report,
		path,
		"not_measurable",
		{"task" = task, "field" = field, "actual" = type_phrase(actual)},
		"The %q field of %q must produce text, a list, or a dictionary, but this produces %s.",
		field,
		task,
		type_phrase(actual),
	)
}

report_collapse_failure :: proc(report: ^Report, error: engine.Run_Error) {
	problem(
		report,
		"$",
		"collapse_failure",
		{"error" = fmt.tprintf("%v", error)},
		"A pure branch of this schema always fails when run (%v); a branch that deterministically fails should never ship.",
		error,
	)
}

report_reserved_key :: proc(report: ^Report, path: string, task: string, key: string) {
	problem(
		report,
		path,
		"reserved_key",
		{"task" = task, "key" = key},
		"The key %q of %q is reserved: keys beginning with \"$\" belong to the engine.",
		key,
		task,
	)
}

// --- shared phrasing ---

// Takes ownership of parameters: it clones every entry into the report's
// allocator and deletes the map the caller passed in, so a report_*
// constructor building a one-off literal doesn't have to free it separately.
@(private)
problem :: proc(report: ^Report, path: string, rule: string, parameters: map[string]string, format: string, arguments: ..any) {
	cloned_parameters := make(map[string]string, allocator = report.allocator)
	for name, value in parameters {
		cloned_parameters[strings.clone(name, report.allocator)] = strings.clone(value, report.allocator)
	}
	delete(parameters)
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
