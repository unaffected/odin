package schema

// The whole of a component, in one record, in the component's own file:
// what it is (id, name, description, input, output — shaped like an MCP
// tool definition), its five lifecycle procs — validate (inputs, author
// time), compile (author time), typecheck (load time), resolve (run time),
// verify (outputs, run time) — and its engine facts (pure, layout). The
// components package derives every engine table from the one schema
// list, so registering a component is exactly one line there.
//
// A composite component has no Kind and no runtime: it sets id = .Invalid,
// leaves typecheck/resolve/verify nil, and its compile proc emits an
// expansion of primitive nodes instead of a node of its own.

import "core:encoding/json"

import "../engine"

Schema :: struct {
	id:          engine.Kind, // the stable identifier; what compile emits and the binary stores (.Invalid for composites)
	name:        string, // the schema "type" name
	description: string, // one sentence: what the component does
	input:       []Field, // the input schema
	output:      engine.Type, // the output schema; .Any only when genuinely unknowable
	validate:    proc(report: ^Report, object: json.Object, path: string) -> Produced,
	compile:     proc(builder: ^Builder, object: json.Object) -> u32,
	typecheck:   proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error,
	resolve:     proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error),
	verify:      proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error,
	pure:        bool, // may the collapse pass pre-calculate it? false is the safe default
	layout:      engine.Reference_Layout, // which of node.a/b/c are child-node references
}

Field :: struct {
	name:        string,
	description: string, // one sentence: what the field means
	shape:       Shape,
	produces:    engine.Type, // Component/Component_List/Component_Map: what the child must output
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
	type:     engine.Type,
	poisoned: bool,
}

POISONED :: Produced {
	poisoned = true,
}

// The schema catalog: schema "type" name → Schema. Populated
// by the components package via its @(init) registration.
schemas: []Schema

find :: proc(name: string) -> (schema: Schema, known: bool) {
	for candidate in schemas {
		if candidate.name == name {
			return candidate, true
		}
	}
	return {}, false
}
