package blueprint

// The declarative half of a component, shaped like an MCP tool definition:
// id, name, description, input, output. A Specification states, as data,
// what a component is, which inputs it accepts, and what output it
// produces — the single source of truth its validation, its error messages,
// and (later) its documentation all derive from. The procedural half is the
// component's five lifecycle procs: validate (inputs, author time), compile
// (author time), typecheck (load time), resolve (run time), and verify
// (outputs, run time).

import "core:encoding/json"

import "../machine"

Specification :: struct {
	id:          machine.Kind, // the stable identifier; what compile emits and the binary stores
	name:        string, // the blueprint "type" name
	description: string, // one sentence: what the component does
	input:       []Field, // the input schema
	output:      machine.Type, // the output schema; .Any only when genuinely unknowable
	validate:    proc(report: ^Report, object: json.Object, path: string) -> Produced,
	compile:     proc(builder: ^Builder, object: json.Object) -> u32,
}

Field :: struct {
	name:        string,
	description: string, // one sentence: what the field means
	shape:       Shape,
	produces:    machine.Type, // Component/Component_List/Component_Map: what the child must output
	requirement: Requirement,
	choices:     []string, // Choice: the allowed strings
}

Shape :: enum {
	Component, // a nested component object
	Component_List, // an array of nested components
	Component_Map, // a JSON object of name -> nested component
	Boolean_Literal, // JSON true or false
	Number_Literal, // a JSON number
	String_Literal, // a JSON string
	Choice, // a JSON string drawn from choices
}

Requirement :: enum {
	Required, // the zero value: fields are required unless said otherwise
	Optional,
}

// What validation concluded a component outputs. poisoned marks a component
// that already failed validation; type checks against a poisoned component
// stay silent, so one authoring mistake reads as one problem.
Produced :: struct {
	type:     machine.Type,
	poisoned: bool,
}

POISONED :: Produced {
	poisoned = true,
}

// The specification catalog: blueprint "type" name → Specification. Populated
// by the components package via its @(init) registration.
specifications: []Specification

specification_for :: proc(name: string) -> (specification: Specification, known: bool) {
	for candidate in specifications {
		if candidate.name == name {
			return candidate, true
		}
	}
	return {}, false
}
