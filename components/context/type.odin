package run_context

// context_type — key: string component — outputs the stored value's type as
// a string: "missing", "null", "boolean", "number", "string", "array", or
// "object". The safe companion to context_get when null is ambiguous.
// node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_type := blueprint.Specification {
	id          = .Context_Type,
	name        = "context_type",
	description = "Outputs the type name of the value stored under a key.",
	input       = {{name = "key", description = "The key to examine.", shape = .Component, produces = {kind = .String}}},
	output      = {kind = .String},
	validate    = validate_context_type,
	compile     = compile_context_type,
	typecheck   = typecheck_context_type,
	resolve     = resolve_context_type,
	verify      = verify_context_type,
	pure        = false,
	layout      = .One,
}

validate_context_type :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_type)
	return {type = {kind = .String}}
}

compile_context_type :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	return blueprint.push(builder, {kind = specification_context_type.id, a = key})
}

typecheck_context_type :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operand(node, index, types) or_return
	types[index] = {kind = .String}
	return .None
}

resolve_context_type :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		value, found := machine.lookup_callback(running_machine, key)
		if !found {
			return "missing", .None
		}
		return machine.type_name_of(value), .None
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	value, present := running_machine.run_context.entries[key]
	if !present {
		return "missing", .None
	}
	return machine.type_name_of(value), .None
}

verify_context_type :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
