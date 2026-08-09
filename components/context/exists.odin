package run_context

// context_exists — key: string component — outputs whether the key is
// present: in the callback frame stack for "$callback..." keys, in the run
// context otherwise. node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_exists := blueprint.Specification {
	id          = .Context_Exists,
	name        = "context_exists",
	description = "Outputs whether a key is present in the run context.",
	input       = {{name = "key", description = "The key to look for.", shape = .Component, produces = {kind = .String}}},
	output      = {kind = .Boolean},
	validate    = validate_context_exists,
	compile     = compile_context_exists,
	typecheck   = typecheck_context_exists,
	resolve     = resolve_context_exists,
	verify      = verify_context_exists,
	pure        = false,
	layout      = .One,
}

validate_context_exists :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_exists)
	return {type = {kind = .Boolean}}
}

compile_context_exists :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	return blueprint.push(builder, {kind = specification_context_exists.id, a = key})
}

typecheck_context_exists :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operand(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_context_exists :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		_, found := machine.lookup_callback(running_machine, key)
		return found, .None
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	_, present := running_machine.run_context.entries[key]
	return present, .None
}

verify_context_exists :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
