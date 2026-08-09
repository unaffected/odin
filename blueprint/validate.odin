package blueprint

// Pass one of compilation. validate walks the raw JSON tree, checking every
// component's inputs against its Specification and collecting every problem
// into the report — never just the first. It returns what the component
// outputs so parents can type-check their children; poisoned means the
// component already failed, which silences downstream checks (cascade
// suppression).

import "core:encoding/json"
import "core:fmt"

import "../machine"

validate :: proc(report: ^Report, value: json.Value, path: string) -> (produced: Produced, name: string) {
	object, is_object := value.(json.Object)
	if !is_object {
		report_not_a_component(report, path)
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
	component_name := string(type_text)
	specification, known := specification_for(component_name)
	if !known {
		report_unknown_component(report, path, component_name)
		return POISONED, ""
	}
	return specification.validate(report, object, path), component_name
}

// What validate_fields concluded about one field, in specification order.
// Component validate procs read these to compute what they output.
Checked_Field :: struct {
	present:  bool,
	produced: Produced, // Component fields (and poisoned on any failure)
	elements: []Produced, // Component_List fields (temp allocator)
	entries:  []Checked_Entry, // Component_Map fields (temp allocator)
}

Checked_Entry :: struct {
	name:     string,
	produced: Produced,
}

// Validates every field on the object against the specification: unknown
// fields, missing fields, field shapes, and — for component fields — what
// each child outputs. Returns one Checked_Field per specification field.
validate_fields :: proc(report: ^Report, object: json.Object, path: string, specification: Specification) -> []Checked_Field {
	outer: for key in object {
		if key == "type" {
			continue
		}
		for field in specification.input {
			if key == field.name {
				continue outer
			}
		}
		report_unknown_field(report, path, specification.name, key)
	}

	checked := make([]Checked_Field, len(specification.input), context.temp_allocator)
	for field, position in specification.input {
		value, present := object[field.name]
		if !present {
			if field.requirement == .Required {
				report_missing_field(report, path, specification.name, field.name)
				checked[position] = {produced = POISONED}
			}
			continue
		}
		checked[position] = validate_field(report, value, path, specification, field)
	}
	return checked
}

@(private)
validate_field :: proc(report: ^Report, value: json.Value, path: string, specification: Specification, field: Field) -> Checked_Field {
	switch field.shape {
	case .Component:
		field_path := fmt.tprintf("%s.%s", path, field.name)
		produced, child_name := validate(report, value, field_path)
		if !produced.poisoned && !machine.assignable(field.produces, produced.type) {
			report_must_produce(report, field_path, specification.name, field.name, field.produces, child_name, produced)
		}
		return {present = true, produced = produced}

	case .Component_List:
		array, is_array := value.(json.Array)
		if !is_array {
			report_field_not_array(report, path, specification.name, field.name)
			return {present = true, produced = POISONED}
		}
		elements := make([]Produced, len(array), context.temp_allocator)
		for element, position in array {
			element_path := fmt.tprintf("%s.%s[%d]", path, field.name, position)
			produced, child_name := validate(report, element, element_path)
			if !produced.poisoned && !machine.assignable(field.produces, produced.type) {
				report_element_must_produce(report, element_path, specification.name, field.name, field.produces, child_name, produced)
			}
			elements[position] = produced
		}
		return {present = true, elements = elements}

	case .Component_Map:
		entry_map, is_object := value.(json.Object)
		if !is_object {
			report_field_not_object(report, path, specification.name, field.name)
			return {present = true, produced = POISONED}
		}
		entries := make([]Checked_Entry, len(entry_map), context.temp_allocator)
		position := 0
		for name, entry in entry_map {
			entry_path := fmt.tprintf("%s.%s.%s", path, field.name, name)
			produced, child_name := validate(report, entry, entry_path)
			if !produced.poisoned && !machine.assignable(field.produces, produced.type) {
				report_entry_must_produce(report, entry_path, specification.name, field.name, field.produces, child_name, produced)
			}
			entries[position] = {name = name, produced = produced}
			position += 1
		}
		return {present = true, entries = entries}

	case .Boolean_Literal:
		if _, is_boolean := value.(json.Boolean); is_boolean {
			return {present = true}
		}
		report_field_not_boolean(report, path, specification.name, field.name)
		return {present = true, produced = POISONED}

	case .Number_Literal:
		if _, is_float := value.(json.Float); is_float {
			return {present = true}
		}
		if _, is_integer := value.(json.Integer); is_integer {
			return {present = true}
		}
		report_field_not_number(report, path, specification.name, field.name)
		return {present = true, produced = POISONED}

	case .String_Literal:
		if _, is_text := value.(json.String); is_text {
			return {present = true}
		}
		report_field_not_string(report, path, specification.name, field.name)
		return {present = true, produced = POISONED}

	case .Choice:
		text, is_text := value.(json.String)
		if !is_text {
			report_field_not_string(report, path, specification.name, field.name)
			return {present = true, produced = POISONED}
		}
		for choice in field.choices {
			if choice == string(text) {
				return {present = true}
			}
		}
		report_field_not_choice(report, path, specification.name, field.name, string(text), field.choices)
		return {present = true, produced = POISONED}
	}
	return {}
}
