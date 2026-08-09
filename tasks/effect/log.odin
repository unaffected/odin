package effect

// log — message: string, level?: "debug"|"info"|"warning"|"error" —
// outputs null. Impure: the host performs the logging. node.a is the
// message string index, node.b is the Log_Level.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_effect_log := schema.Schema {
	id          = .Log,
	name        = "effect.log",
	description = "Asks the host to log a message; outputs null.",
	input       = {
		{name = "message", description = "The message to log.", shape = .Text_Literal},
		{name = "level", description = "The severity to log at; info when absent.", shape = .Choice, requirement = .Optional, choices = {"debug", "info", "warning", "error"}},
	},
	output      = {kind = .Null},
	validate    = validate_effect_log,
	compile     = compile_effect_log,
	typecheck   = typecheck_effect_log,
	resolve     = resolve_effect_log,
	verify      = verify_effect_log,
	pure        = false,
}

validate_effect_log :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_effect_log)
	return {type = {kind = .Null}}
}

compile_effect_log :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.text_of(object, "message")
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
	return schema.push(builder, schema_effect_log.id, engine.text_operand(schema.intern(builder, message)), engine.immediate_operand(u32(level)))
}

typecheck_effect_log :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	_ = engine.text_ref(operands[0]) or_return
	level := engine.immediate(operands[1]) or_return
	if level > u32(max(engine.Log_Level)) {
		return .Invalid_Level
	}
	types[index] = {kind = .Null}
	return .None
}

resolve_effect_log :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	// Validate the inputs before asking the host for the effect.
	operands := engine.operands(running_engine, node) or_return
	message := engine.operand_text(running_engine, operands[0]) or_return
	level := engine.operand_payload(operands[1])
	if level > u32(max(engine.Log_Level)) {
		return nil, .Invalid_Node
	}
	host := running_engine.host
	if host.log == nil {
		return nil, .Effect_Failed
	}
	if !host.log(host.user, engine.Log_Level(level), message) {
		return nil, .Effect_Failed
	}
	return nil, .None
}

verify_effect_log :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
