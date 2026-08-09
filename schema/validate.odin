package schema

// Pass one of compilation. validate walks the raw JSON tree, checking every
// task's inputs against its Schema and collecting every problem
// into the report — never just the first. It returns what the task
// outputs so parents can type-check their children; poisoned means the
// task already failed, which silences downstream checks (cascade
// suppression).

import "core:encoding/json"
import "core:fmt"

import "../engine"

validate :: proc(report: ^Report, value: json.Value, path: string) -> (produced: Produced, name: string) {
	object, is_dictionary := value.(json.Object)
	if !is_dictionary {
		report_not_a_task(report, path)
		return POISONED, ""
	}
	type_value, has_type := object["type"]
	if !has_type {
		report_missing_type(report, path)
		return POISONED, ""
	}
	type_text, type_is_text := type_value.(json.String)
	if !type_is_text {
		report_type_not_text(report, path)
		return POISONED, ""
	}
	task_name := string(type_text)
	schema, known := find(task_name)
	if !known {
		if resolved, is_alias := find_alias(task_name); is_alias {
			return validate_alias(report, object, path, resolved), task_name
		}
		report_unknown_task(report, path, task_name)
		return POISONED, ""
	}
	return schema.validate(report, object, path), task_name
}

// What validate_fields concluded about one field, in schema order.
// Task validate procs read these to compute what they output.
Checked_Field :: struct {
	present:  bool,
	produced: Produced, // Task fields (and poisoned on any failure)
	elements: []Produced, // Task_List fields (temp allocator)
	entries:  []Checked_Entry, // Task_Map fields (temp allocator)
}

Checked_Entry :: struct {
	name:     string,
	produced: Produced,
}

// Validates every field on the object against the schema: unknown
// fields, missing fields, field shapes, and — for task fields — what
// each child outputs. Returns one Checked_Field per schema field.
validate_fields :: proc(report: ^Report, object: json.Object, path: string, schema: Schema) -> []Checked_Field {
	outer: for key in object {
		if key == "type" {
			continue
		}
		for field in schema.input {
			if key == field.name {
				continue outer
			}
		}
		report_unknown_field(report, path, schema.name, key)
	}

	checked := make([]Checked_Field, len(schema.input), context.temp_allocator)
	for field, position in schema.input {
		value, present := object[field.name]
		if !present {
			if field.requirement == .Required {
				report_missing_field(report, path, schema.name, field.name)
				checked[position] = {produced = POISONED}
			}
			continue
		}
		checked[position] = validate_field(report, value, path, schema, field)
	}
	return checked
}

@(private)
validate_field :: proc(report: ^Report, value: json.Value, path: string, schema: Schema, field: Field) -> Checked_Field {
	switch field.shape {
	case .Task:
		field_path := fmt.tprintf("%s.%s", path, field.name)
		produced, child_name := validate(report, value, field_path)
		if !produced.poisoned && !engine.assignable(field.produces, produced.type) {
			report_must_produce(report, field_path, schema.name, field.name, field.produces, child_name, produced)
		}
		return {present = true, produced = produced}

	case .Task_List:
		array, is_list := value.(json.Array)
		if !is_list {
			report_field_not_list(report, path, schema.name, field.name)
			return {present = true, produced = POISONED}
		}
		elements := make([]Produced, len(array), context.temp_allocator)
		for element, position in array {
			element_path := fmt.tprintf("%s.%s[%d]", path, field.name, position)
			produced, child_name := validate(report, element, element_path)
			if !produced.poisoned && !engine.assignable(field.produces, produced.type) {
				report_element_must_produce(report, element_path, schema.name, field.name, field.produces, child_name, produced)
			}
			elements[position] = produced
		}
		return {present = true, elements = elements}

	case .Task_Map:
		entry_map, is_dictionary := value.(json.Object)
		if !is_dictionary {
			report_field_not_dictionary(report, path, schema.name, field.name)
			return {present = true, produced = POISONED}
		}
		entries := make([]Checked_Entry, len(entry_map), context.temp_allocator)
		position := 0
		for name, entry in entry_map {
			entry_path := fmt.tprintf("%s.%s.%s", path, field.name, name)
			produced, child_name := validate(report, entry, entry_path)
			if !produced.poisoned && !engine.assignable(field.produces, produced.type) {
				report_entry_must_produce(report, entry_path, schema.name, field.name, field.produces, child_name, produced)
			}
			entries[position] = {name = name, produced = produced}
			position += 1
		}
		return {present = true, entries = entries}

	case .Toggle_Literal:
		if _, is_toggle := value.(json.Boolean); is_toggle {
			return {present = true}
		}
		report_field_not_toggle(report, path, schema.name, field.name)
		return {present = true, produced = POISONED}

	case .Number_Literal:
		if _, is_float := value.(json.Float); is_float {
			return {present = true}
		}
		if _, is_integer := value.(json.Integer); is_integer {
			return {present = true}
		}
		report_field_not_number(report, path, schema.name, field.name)
		return {present = true, produced = POISONED}

	case .Text_Literal:
		if _, is_text := value.(json.String); is_text {
			return {present = true}
		}
		report_field_not_text(report, path, schema.name, field.name)
		return {present = true, produced = POISONED}

	case .Choice:
		text, is_text := value.(json.String)
		if !is_text {
			report_field_not_text(report, path, schema.name, field.name)
			return {present = true, produced = POISONED}
		}
		for choice in field.choices {
			if choice == string(text) {
				return {present = true}
			}
		}
		report_field_not_choice(report, path, schema.name, field.name, string(text), field.choices)
		return {present = true, produced = POISONED}
	}
	return {}
}
