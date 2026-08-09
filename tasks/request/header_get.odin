package request

// header_get — message: a Request- or Response-shaped dictionary task,
// name: text task, fallback?: any task — reads a header,
// matching names case-insensitively (the reason this is not plain get).
// A missing header resolves the fallback, or null. A message without an
// dictionary-shaped "headers" property is a run error — unlike get's misses,
// the message shape is this domain's contract. node.a = message,
// node.b = name, node.c = fallback.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_request_header_get := schema.Schema {
	id          = .Header_Get,
	name        = "request.header_get",
	description = "Reads a header from a request or response, case-insensitively.",
	input       = {
		{name = "message", description = "The request or response dictionary.", shape = .Task, produces = {kind = .Any}},
		{name = "name", description = "The header name.", shape = .Task, produces = {kind = .Text}},
		{name = "fallback", description = "Resolved when the header is missing.", shape = .Task, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_request_header_get,
	compile     = compile_request_header_get,
	typecheck   = typecheck_request_header_get,
	resolve     = resolve_request_header_get,
	verify      = verify_request_header_get,
	pure        = true,
}

validate_request_header_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_request_header_get)
	return {type = {kind = .Any}}
}

compile_request_header_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.field(builder, object, "message")
	name := schema.field(builder, object, "name")
	if fallback, present := schema.optional_field(builder, object, "fallback"); present {
		return schema.push(builder, schema_request_header_get.id, engine.node_operand(message), engine.node_operand(name), engine.node_operand(fallback))
	}
	return schema.push(builder, schema_request_header_get.id, engine.node_operand(message), engine.node_operand(name))
}

typecheck_request_header_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count != 2 && node.count != 3 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	_ = engine.node_ref(operands[0]) or_return
	name := engine.node_ref(operands[1]) or_return
	if types[name].kind != .Text && types[name].kind != .Any {
		return .Type_Error
	}
	if node.count == 3 {
		_ = engine.node_ref(operands[2]) or_return
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_request_header_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	headers := resolve_message_headers(running_engine, operands[0]) or_return
	wanted := engine.resolve_string_operand(running_engine, operands[1]) or_return
	for name, header_value in headers {
		if strings.equal_fold(name, wanted) {
			return header_value, .None
		}
	}
	if len(operands) < 3 {
		return nil, .None
	}
	return engine.resolve_operand(running_engine, operands[2])
}

// Resolves a message operand and returns its "headers" dictionary.
@(private)
resolve_message_headers :: proc(running_engine: ^engine.Engine, operand: u32) -> (headers: map[string]engine.Value, error: engine.Run_Error) {
	subject := engine.resolve_operand(running_engine, operand) or_return
	message, message_is_dictionary := subject.(map[string]engine.Value)
	if !message_is_dictionary {
		return nil, .Type_Mismatch
	}
	headers_value, headers_present := message["headers"]
	if !headers_present || headers_value == nil {
		return nil, .Type_Mismatch
	}
	entries, headers_are_dictionary := headers_value.(map[string]engine.Value)
	if !headers_are_dictionary {
		return nil, .Type_Mismatch
	}
	return entries, .None
}

verify_request_header_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
