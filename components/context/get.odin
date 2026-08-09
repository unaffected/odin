package run_context

// context_get — key: string component, fallback?: any component — reads the
// value stored under key in the run context. "$callback..." keys read the
// machine's callback frame stack instead of the map. A missing key resolves
// the fallback, or null without one. node.a = key, node.b = fallback.
//
// (The package is run_context because context is an Odin keyword; the
// directory and the blueprint names keep the concept's name.)

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_get := blueprint.Specification {
	id          = .Context_Get,
	name        = "context_get",
	description = "Reads the value stored under a key in the run context.",
	input       = {
		{name = "key", description = "The key to read.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the key is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_context_get,
	compile     = compile_context_get,
	typecheck   = typecheck_context_get,
	resolve     = resolve_context_get,
	verify      = verify_context_get,
	pure        = false,
	layout      = .One_Optional,
}

validate_context_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_get)
	return {type = {kind = .Any}}
}

compile_context_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_context_get.id, a = key, b = fallback})
}

typecheck_context_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operand_with_optional(node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_context_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		if value, found := machine.lookup_callback(running_machine, key); found {
			return value, .None
		}
		return resolve_context_missing(running_machine, node.b)
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	if value, present := running_machine.run_context.entries[key]; present {
		return value, .None
	}
	return resolve_context_missing(running_machine, node.b)
}

// Shared by the reading context components: a miss resolves the fallback
// node, or null when the blueprint gave none.
resolve_context_missing :: proc(running_machine: ^machine.Machine, fallback: u32) -> (result: machine.Value, error: machine.Run_Error) {
	if fallback == machine.NIL_INDEX {
		return nil, .None
	}
	return machine.resolve(running_machine, fallback)
}

verify_context_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
