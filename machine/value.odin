package machine

// What a component produces when the machine runs it. nil is the null value.
//
// Strings point into the program's string table. Arrays and objects are
// allocated in context.temp_allocator as they resolve — a caller that keeps
// a result past temp_allocator's lifetime clones it with clone_value.

import "core:strings"

Value :: union {
	bool,
	f64,
	string,
	[]Value,
	map[string]Value,
}

Log_Level :: enum u8 {
	Debug,
	Info,
	Warning,
	Error,
}

// Deep structural equality, the run-time counterpart of same_type.
equal_values :: proc(left, right: Value) -> bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	switch left_value in left {
	case bool:
		right_value, matches := right.(bool)
		return matches && left_value == right_value
	case f64:
		right_value, matches := right.(f64)
		return matches && left_value == right_value
	case string:
		right_value, matches := right.(string)
		return matches && left_value == right_value
	case []Value:
		right_value, matches := right.([]Value)
		if !matches || len(left_value) != len(right_value) {
			return false
		}
		for element, position in left_value {
			if !equal_values(element, right_value[position]) {
				return false
			}
		}
		return true
	case map[string]Value:
		right_value, matches := right.(map[string]Value)
		if !matches || len(left_value) != len(right_value) {
			return false
		}
		for name, element in left_value {
			counterpart, present := right_value[name]
			if !present || !equal_values(element, counterpart) {
				return false
			}
		}
		return true
	}
	return false
}

// Frees a value clone_value produced with the given allocator.
destroy_value :: proc(value: Value, allocator := context.allocator) {
	switch container in value {
	case bool:
	case f64:
	case string:
		delete(container, allocator)
	case []Value:
		for element in container {
			destroy_value(element, allocator)
		}
		delete(container, allocator)
	case map[string]Value:
		for name, element in container {
			delete(name, allocator)
			destroy_value(element, allocator)
		}
		delete(container)
	}
}

// The standard JSON name of a value's run-time type; context_type speaks
// these, plus "missing" (spoken there, never here) for absent keys.
type_name_of :: proc(value: Value) -> string {
	switch _ in value {
	case bool:
		return "boolean"
	case f64:
		return "number"
	case string:
		return "string"
	case []Value:
		return "array"
	case map[string]Value:
		return "object"
	}
	return "null"
}

// Deep copy into the given allocator, strings included, so a result outlives
// both the program it came from and the temp allocator it resolved in.
clone_value :: proc(value: Value, allocator := context.allocator) -> Value {
	switch source in value {
	case bool:
		return source
	case f64:
		return source
	case string:
		return strings.clone(source, allocator)
	case []Value:
		elements := make([]Value, len(source), allocator)
		for element, position in source {
			elements[position] = clone_value(element, allocator)
		}
		return elements
	case map[string]Value:
		entries := make(map[string]Value, allocator = allocator)
		for name, element in source {
			entries[strings.clone(name, allocator)] = clone_value(element, allocator)
		}
		return entries
	}
	return nil
}
