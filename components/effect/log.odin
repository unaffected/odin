package effect

// log — message: string, level?: "debug"|"info"|"warning"|"error" —
// outputs null. Impure: the host performs the logging. node.a is the
// message string index, node.b is the Log_Level.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_effect_log := blueprint.Specification {
	id          = .Log,
	name        = "log",
	description = "Asks the host to log a message; outputs null.",
	input       = {
		{name = "message", description = "The message to log.", shape = .String_Literal},
		{name = "level", description = "The severity to log at; info when absent.", shape = .Choice, requirement = .Optional, choices = {"debug", "info", "warning", "error"}},
	},
	output      = {kind = .Null},
	validate    = validate_effect_log,
	compile     = compile_effect_log,
	typecheck   = typecheck_effect_log,
	resolve     = resolve_effect_log,
	verify      = verify_effect_log,
	pure        = false,
	layout      = .Leaf,
}

validate_effect_log :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_effect_log)
	return {type = {kind = .Null}}
}

compile_effect_log :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	message := blueprint.string_of(object, "message")
	level := machine.Log_Level.Info
	if value, present := object["level"]; present {
		switch string(value.(json.String)) {
		case "debug":
			level = .Debug
		case "info":
			level = .Info
		case "warning":
			level = .Warning
		case "error":
			level = .Error
		}
	}
	return blueprint.push(builder, {kind = specification_effect_log.id, a = blueprint.intern(builder, message), b = u32(level)})
}

typecheck_effect_log :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= u32(len(program.strings)) {
		return .Invalid_String
	}
	if node.b > u32(max(machine.Log_Level)) {
		return .Invalid_Level
	}
	types[index] = {kind = .Null}
	return .None
}

resolve_effect_log :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	// Validate the inputs before asking the host for the effect.
	if node.a >= u32(len(running_machine.program.strings)) || node.b > u32(max(machine.Log_Level)) {
		return nil, .Invalid_Node
	}
	host := running_machine.host
	if host.log == nil {
		return nil, .Effect_Failed
	}
	if !host.log(host.user, machine.Log_Level(node.b), running_machine.program.strings[node.a]) {
		return nil, .Effect_Failed
	}
	return nil, .None
}

verify_effect_log :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Null)
}
