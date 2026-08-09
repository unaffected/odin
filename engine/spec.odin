package engine

// Verification specs: the two ways value.verify checks a value against an
// MCP-style schema, and the one set of findings both of them produce.
//
// The supported schema subset is fixed: `type` (one of "null", "boolean",
// "number", "string", "array", "object"), `properties`, `required`, and
// `items`. Unknown keys are ignored, so a richer schema still verifies
// against the part this round understands.
//
// Two rules about what a schema means here, both deliberate and both
// upheld identically by the static and the dynamic path:
//
//   Open world. A property the value carries and the schema does not name
//   is accepted, with no finding. A schema says what must be true, not
//   what may exist — extra keys in a host's answer are normal, and a
//   verify that rejected them would break on every upstream addition.
//
//   `required` may only name a declared property. `{"type": "object",
//   "required": ["name"]}` with no `properties` entry for "name" is a
//   broken schema, not a gate: the flat spec carries the required flag on
//   a property's own spec node, so a name with nothing to hang it on would
//   silently verify everything. The static path rejects it at author time
//   (invalid_verify_schema); the dynamic path appends a schema_invalid
//   finding and fails the run. The same holds for a `required` entry that
//   is not text.
//
// --- the flat spec ---
//
// An authored schema whose whole subtree is literal compiles away: no
// dictionary is built at run time and nothing is interpreted. The schema
// becomes a preorder run of operand words, two per spec node, children
// following their parent:
//
//   word 0  immediate — the expected kind in the low 3 bits (the Type_Kind
//                       values: 0 null, 1 toggle, 2 number, 3 text, 4 list,
//                       5 dictionary)
//                     | 0x8 when this is a required property
//                     | the child-spec count << 4 (a dictionary's property
//                       count; 1 for a list that declares `items`, else 0)
//   word 1  text ref  — the property name this spec belongs to; the empty
//                       string for the root and for a list's item spec
//
// A dictionary's property specs follow in sorted name order, so the spec —
// and therefore the finding bag — is deterministic. check_flat_spec walks
// these words directly against the value.
//
// --- the dynamic schema ---
//
// A schema that is computed (read from context, fetched, assembled) stays a
// value, and check_dynamic_schema interprets it at run time. It sorts the
// property names before walking, so it visits properties in exactly the
// order the flat spec stores them: for the same value and the same schema,
// the two procs append the same findings, in the same order, with the same
// parameters.
//
// --- findings ---
//
//   type    {expected, actual}  the value is the wrong kind (both parameters
//                               are platform type names: null, toggle,
//                               number, text, list, dictionary)
//   required {}                 a required property is absent
//   schema_invalid {}           the schema itself is not a schema — dynamic
//                               only; the static form catches this at
//                               author time instead
//
// Paths use the finding path grammar with the root spelled "$":
// "$.name", "$.items.2", "$.items.2.quantity" — indexes, no brackets.

import "core:fmt"
import "core:slice"

// node.flags on a Verify node: 0 is the static (flat spec) form, this is
// the dynamic form whose second operand is a schema node ref.
VERIFY_DYNAMIC_SCHEMA :: u8(1)

// --- spec word layout ---

SPEC_KIND_MASK :: u32(0x7)
SPEC_REQUIRED_FLAG :: u32(0x8)
SPEC_CHILD_COUNT_SHIFT :: u32(4)

// The immediate operand heading one spec node.
spec_header :: proc(kind: Type_Kind, required: bool, child_count: u32) -> u32 {
	header := u32(kind) & SPEC_KIND_MASK | child_count << SPEC_CHILD_COUNT_SHIFT
	if required {
		header |= SPEC_REQUIRED_FLAG
	}
	return immediate_operand(header)
}

spec_kind :: proc(header: u32) -> Type_Kind {
	return Type_Kind(operand_payload(header) & SPEC_KIND_MASK)
}

spec_required :: proc(header: u32) -> bool {
	return operand_payload(header) & SPEC_REQUIRED_FLAG != 0
}

spec_child_count :: proc(header: u32) -> int {
	return int(operand_payload(header) >> SPEC_CHILD_COUNT_SHIFT)
}

// --- the static path ---

// Walks `value` against the flat spec starting at words[cursor], appending
// findings under `path`. Returns the cursor past this spec node (its whole
// subtree) and whether the value matched. A mismatched kind is reported and
// its subtree skipped: one finding per wrong thing, not one per descendant.
check_flat_spec :: proc(engine: ^Engine, words: []u32, cursor: int, value: Value, path: string) -> (next: int, matched: bool) {
	if cursor + 1 >= len(words) {
		// Unreachable after typecheck, which walks the whole spec at load
		// time; a malformed spec fails rather than reads past the pool.
		return len(words), false
	}
	expected := spec_kind(words[cursor])
	actual := kind_of_value(value)
	if actual != expected {
		report_type_mismatch(engine, path, expected, actual)
		return skip_flat_spec(words, cursor), false
	}

	matched = true
	#partial switch expected {
	case .Dictionary:
		entries := value.(map[string]Value)
		next = cursor + 2
		for _ in 0 ..< spec_child_count(words[cursor]) {
			if next + 1 >= len(words) {
				return len(words), false
			}
			name, name_error := operand_text(engine, words[next + 1])
			if name_error != .None {
				return len(words), false
			}
			property_path := fmt.tprintf("%s.%s", path, name)
			property_value, present := entries[name]
			if !present {
				if spec_required(words[next]) {
					append_finding(engine, property_path, "required", false, nil)
					matched = false
				}
				next = skip_flat_spec(words, next)
				continue
			}
			property_next, property_matched := check_flat_spec(engine, words, next, property_value, property_path)
			next = property_next
			matched = matched && property_matched
		}

	case .List:
		if spec_child_count(words[cursor]) == 0 {
			return skip_flat_spec(words, cursor), true
		}
		for element, position in value.([]Value) {
			element_path := fmt.tprintf("%s.%d", path, position)
			_, element_matched := check_flat_spec(engine, words, cursor + 2, element, element_path)
			matched = matched && element_matched
		}
		next = skip_flat_spec(words, cursor + 2)

	case:
		next = skip_flat_spec(words, cursor)
	}
	return
}

// The cursor past the spec node at `cursor`, including its children.
@(private = "file")
skip_flat_spec :: proc(words: []u32, cursor: int) -> int {
	if cursor + 1 >= len(words) {
		return len(words)
	}
	next := cursor + 2
	for _ in 0 ..< spec_child_count(words[cursor]) {
		next = skip_flat_spec(words, next)
	}
	return next
}

// Load-time structural check of one flat spec node, which also re-derives
// the output type value.verify refines to. Returns the cursor past this
// spec node.
typecheck_flat_spec :: proc(program: Program, words: []u32, cursor: int) -> (type: Type, next: int, error: Load_Error) {
	if cursor + 1 >= len(words) {
		return {}, len(words), .Invalid_Operand
	}
	header := immediate(words[cursor]) or_return
	_ = text_ref(words[cursor + 1]) or_return
	kind := Type_Kind(header & SPEC_KIND_MASK)
	if kind == .Any {
		// 6 and 7 are not spec kinds: every spec node names a concrete shape.
		return {}, len(words), .Invalid_Operand
	}
	child_count := int(header >> SPEC_CHILD_COUNT_SHIFT)
	next = cursor + 2

	#partial switch kind {
	case .Dictionary:
		properties := make([]Property, child_count, context.temp_allocator)
		for position in 0 ..< child_count {
			if next + 1 >= len(words) {
				return {}, len(words), .Invalid_Operand
			}
			property_name := text_ref(words[next + 1]) or_return
			property_type, property_next, property_error := typecheck_flat_spec(program, words, next)
			if property_error != .None {
				return {}, len(words), property_error
			}
			properties[position] = {name = program.strings[property_name], type = property_type}
			next = property_next
		}
		return {kind = .Dictionary, properties = properties}, next, .None

	case .List:
		if child_count == 0 {
			return {kind = .List}, next, .None
		}
		if child_count != 1 {
			return {}, len(words), .Invalid_Operand
		}
		item_type, item_next, item_error := typecheck_flat_spec(program, words, next)
		if item_error != .None {
			return {}, len(words), item_error
		}
		return {kind = .List, items = new_clone(item_type, context.temp_allocator)}, item_next, .None

	case:
		if child_count != 0 {
			return {}, len(words), .Invalid_Operand
		}
		return {kind = kind}, next, .None
	}
}

// --- the dynamic path ---

// Interprets a schema value at run time and checks `value` against it,
// appending the same findings check_flat_spec would for the same mismatch.
// A schema that is not a schema appends `schema_invalid` at `path` and
// fails.
check_dynamic_schema :: proc(engine: ^Engine, schema_value: Value, value: Value, path: string) -> (matched: bool) {
	definition, is_dictionary := schema_value.(map[string]Value)
	if !is_dictionary {
		append_finding(engine, path, "schema_invalid", false, nil)
		return false
	}
	expected, is_schema := schema_kind_of(definition)
	if !is_schema {
		append_finding(engine, path, "schema_invalid", false, nil)
		return false
	}

	actual := kind_of_value(value)
	if actual != expected {
		report_type_mismatch(engine, path, expected, actual)
		return false
	}

	#partial switch expected {
	case .Dictionary:
		properties, properties_are_a_dictionary := schema_properties(definition)
		if !properties_are_a_dictionary {
			append_finding(engine, path, "schema_invalid", false, nil)
			return false
		}
		required, required_is_a_list := schema_required(definition)
		if !required_is_a_list || !required_names_are_declared(properties, required) {
			append_finding(engine, path, "schema_invalid", false, nil)
			return false
		}
		entries := value.(map[string]Value)
		matched = true
		for name in sorted_names(properties) {
			property_path := fmt.tprintf("%s.%s", path, name)
			property_value, present := entries[name]
			if !present {
				if slice.contains(required, name) {
					append_finding(engine, property_path, "required", false, nil)
					matched = false
				}
				continue
			}
			property_matched := check_dynamic_schema(engine, properties[name], property_value, property_path)
			matched = matched && property_matched
		}
		return matched

	case .List:
		items, declares_items := definition["items"]
		if !declares_items {
			return true
		}
		matched = true
		for element, position in value.([]Value) {
			element_path := fmt.tprintf("%s.%d", path, position)
			element_matched := check_dynamic_schema(engine, items, element, element_path)
			matched = matched && element_matched
		}
		return matched
	}
	return true
}

// The output type a schema value refines a verified value to: the same
// structural type the flat spec re-derives at load time. ok is false when
// the value is not a schema in the supported subset.
type_of_schema_value :: proc(schema_value: Value, allocator := context.temp_allocator) -> (type: Type, ok: bool) {
	definition, is_dictionary := schema_value.(map[string]Value)
	if !is_dictionary {
		return {}, false
	}
	kind, is_schema := schema_kind_of(definition)
	if !is_schema {
		return {}, false
	}

	#partial switch kind {
	case .Dictionary:
		properties, properties_are_a_dictionary := schema_properties(definition)
		if !properties_are_a_dictionary {
			return {}, false
		}
		required, required_is_a_list := schema_required(definition)
		if !required_is_a_list || !required_names_are_declared(properties, required) {
			return {}, false
		}
		names := sorted_names(properties)
		typed := make([]Property, len(names), allocator)
		for name, position in names {
			property_type, property_is_schema := type_of_schema_value(properties[name], allocator)
			if !property_is_schema {
				return {}, false
			}
			typed[position] = {name = name, type = property_type}
		}
		return {kind = .Dictionary, properties = typed}, true

	case .List:
		items, declares_items := definition["items"]
		if !declares_items {
			return {kind = .List}, true
		}
		item_type, item_is_schema := type_of_schema_value(items, allocator)
		if !item_is_schema {
			return {}, false
		}
		return {kind = .List, items = new_clone(item_type, allocator)}, true
	}
	return {kind = kind}, true
}

// The expected kind a schema value's "type" names, in the MCP vocabulary.
schema_kind_of :: proc(definition: map[string]Value) -> (kind: Type_Kind, ok: bool) {
	named, has_type := definition["type"]
	if !has_type {
		return .Null, false
	}
	name, is_text := named.(string)
	if !is_text {
		return .Null, false
	}
	switch name {
	case "null":
		return .Null, true
	case "boolean":
		return .Toggle, true
	case "number":
		return .Number, true
	case "string":
		return .Text, true
	case "array":
		return .List, true
	case "object":
		return .Dictionary, true
	}
	return .Null, false
}

// The schema's `properties`: an empty map when absent, ok false when
// present but not a dictionary.
schema_properties :: proc(definition: map[string]Value) -> (properties: map[string]Value, ok: bool) {
	declared, present := definition["properties"]
	if !present {
		return nil, true
	}
	entries, is_dictionary := declared.(map[string]Value)
	if !is_dictionary {
		return nil, false
	}
	return entries, true
}

// The schema's `required` names: empty when absent, ok false when present
// but not a list of text — `required` names properties, and a property name
// is text, so a non-text entry means the schema is not a schema.
schema_required :: proc(definition: map[string]Value) -> (names: []string, ok: bool) {
	declared, present := definition["required"]
	if !present {
		return nil, true
	}
	elements, is_list := declared.([]Value)
	if !is_list {
		return nil, false
	}
	gathered := make([dynamic]string, 0, len(elements), context.temp_allocator)
	for element in elements {
		name, is_text := element.(string)
		if !is_text {
			return nil, false
		}
		append(&gathered, name)
	}
	return gathered[:], true
}

// Every required name must be a property the schema declares. Without this
// a schema could require what it never describes — the flat spec hangs the
// required flag on a property entry, so a name with no entry would silently
// gate nothing, and `{"type": "object", "required": ["name"]}` would accept
// every object. It is not a mismatch in the value; it is a broken schema.
required_names_are_declared :: proc(properties: map[string]Value, required: []string) -> bool {
	for name in required {
		if name not_in properties {
			return false
		}
	}
	return true
}

// --- shared ---

// The property names of a schema's `properties`, sorted: the one order both
// check paths walk, and the order the flat spec is built in.
@(private = "file")
sorted_names :: proc(properties: map[string]Value) -> []string {
	names := make([dynamic]string, 0, len(properties), context.temp_allocator)
	for name in properties {
		append(&names, name)
	}
	slice.sort(names[:])
	return names[:]
}

// The run-time kind of a value.
kind_of_value :: proc(value: Value) -> Type_Kind {
	switch _ in value {
	case bool:
		return .Toggle
	case f64:
		return .Number
	case string:
		return .Text
	case []Value:
		return .List
	case map[string]Value:
		return .Dictionary
	}
	return .Null
}

// The platform name of a kind, as findings spell it.
name_of_kind :: proc(kind: Type_Kind) -> string {
	switch kind {
	case .Null:
		return "null"
	case .Toggle:
		return "toggle"
	case .Number:
		return "number"
	case .Text:
		return "text"
	case .List:
		return "list"
	case .Dictionary:
		return "dictionary"
	case .Any:
		return "any"
	}
	return "any"
}

@(private = "file")
report_type_mismatch :: proc(engine: ^Engine, path: string, expected: Type_Kind, actual: Type_Kind) {
	parameters := make(map[string]Value, allocator = context.temp_allocator)
	parameters["expected"] = name_of_kind(expected)
	parameters["actual"] = name_of_kind(actual)
	append_finding(engine, path, "type", false, parameters)
}
