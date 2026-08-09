package effect

// log — message: string, level?: "debug"|"info"|"warning"|"error" —
// outputs null. Impure: the host performs the logging. node.a is the
// message string index, node.b is the Log_Level.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_effect_log := schema.Schema {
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

validate_effect_log :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_effect_log)
	return {type = {kind = .Null}}
}

compile_effect_log :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.string_of(object, "message")
	level := engine.Log_Level.Info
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
	return schema.push(builder, {kind = schema_effect_log.id, a = schema.intern(builder, message), b = u32(level)})
}

typecheck_effect_log :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= u32(len(program.strings)) {
		return .Invalid_String
	}
	if node.b > u32(max(engine.Log_Level)) {
		return .Invalid_Level
	}
	types[index] = {kind = .Null}
	return .None
}

resolve_effect_log :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	// Validate the inputs before asking the host for the effect.
	if node.a >= u32(len(running_engine.program.strings)) || node.b > u32(max(engine.Log_Level)) {
		return nil, .Invalid_Node
	}
	host := running_engine.host
	if host.log == nil {
		return nil, .Effect_Failed
	}
	if !host.log(host.user, engine.Log_Level(node.b), running_engine.program.strings[node.a]) {
		return nil, .Effect_Failed
	}
	return nil, .None
}

verify_effect_log :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
