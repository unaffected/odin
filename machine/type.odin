package machine

// The static type of a component's output, established at author time by the
// compiler and re-established at load time by typecheck. Types are structural:
// an array knows what its elements are, an object knows the name and type of
// each property. Nothing here is stored in the binary — both ends compute
// types from the nodes themselves.

Type_Kind :: enum u8 {
	Null, // produces no value (null, noop, log)
	Boolean,
	Number,
	String,
	Array,
	Object,
	Any, // genuinely unknowable statically (e.g. a conditional whose branches disagree)
}

Type :: struct {
	kind:       Type_Kind,
	items:      ^Type, // Array: the element type; nil when unknown (an empty or mixed array)
	properties: []Property, // Object: the property types; nil when unknown
}

Property :: struct {
	name: string,
	type: Type,
}

// Structural equality. Object properties compare by name, not by position.
same_type :: proc(left, right: Type) -> bool {
	if left.kind != right.kind {
		return false
	}
	switch left.kind {
	case .Array:
		if (left.items == nil) != (right.items == nil) {
			return false
		}
		return left.items == nil || same_type(left.items^, right.items^)
	case .Object:
		if len(left.properties) != len(right.properties) {
			return false
		}
		for property in left.properties {
			match, found := property_of(right, property.name)
			if !found || !same_type(property.type, match.type) {
				return false
			}
		}
		return true
	case .Null, .Boolean, .Number, .String, .Any:
		return true
	}
	return true
}

// The join of two output types: the type itself when they agree, Any when
// they genuinely diverge. This is how conditionals and array elements type.
join :: proc(left, right: Type) -> Type {
	return same_type(left, right) ? left : Type{kind = .Any}
}

// May a value of the actual type flow where the expected type is required?
// Any is assignable in both directions: as an expectation it accepts
// everything, and as an actual it is welcome anywhere — dynamic values
// (context reads, parsed JSON, host answers) are re-checked at run time.
assignable :: proc(expected, actual: Type) -> bool {
	if expected.kind == .Any {
		return true
	}
	if actual.kind == .Any {
		// A dynamic value (context, parsed JSON, host answers) may flow into
		// any input; the run-time operand checks enforce the contract when
		// the value actually arrives.
		return true
	}
	if expected.kind != actual.kind {
		return false
	}
	switch expected.kind {
	case .Array:
		// An actual with unknown items (an empty or mixed array) is accepted;
		// its elements are re-verified at run time anyway.
		if expected.items == nil || actual.items == nil {
			return true
		}
		return assignable(expected.items^, actual.items^)
	case .Object:
		for property in expected.properties {
			match, found := property_of(actual, property.name)
			if !found || !assignable(property.type, match.type) {
				return false
			}
		}
		return true
	case .Null, .Boolean, .Number, .String, .Any:
		return true
	}
	return true
}

property_of :: proc(type: Type, name: string) -> (property: Property, found: bool) {
	for candidate in type.properties {
		if candidate.name == name {
			return candidate, true
		}
	}
	return {}, false
}
