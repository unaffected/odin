package http

// header_get — message: a Request- or Response-shaped dictionary component,
// name: text component, fallback?: any component — reads a header,
// matching names case-insensitively (the reason this is not plain get).
// A missing header resolves the fallback, or null. A message without an
// dictionary-shaped "headers" property is a run error — unlike get's misses,
// the message shape is this domain's contract. node.a = message,
// node.b = name, node.c = fallback.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_http_header_get := schema.Schema {
	id          = .Header_Get,
	name        = "header_get",
	description = "Reads a header from a request or response, case-insensitively.",
	input       = {
		{name = "message", description = "The request or response dictionary.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name.", shape = .Component, produces = {kind = .Text}},
		{name = "fallback", description = "Resolved when the header is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_header_get,
	compile     = compile_http_header_get,
	typecheck   = typecheck_http_header_get,
	resolve     = resolve_http_header_get,
	verify      = verify_http_header_get,
	pure        = true,
	layout      = .Two_Optional,
}

validate_http_header_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_header_get)
	return {type = {kind = .Any}}
}

compile_http_header_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.field(builder, object, "message")
	name := schema.field(builder, object, "name")
	fallback := schema.optional_field(builder, object, "fallback")
	return schema.push(builder, {kind = schema_http_header_get.id, a = message, b = name, c = fallback})
}

typecheck_http_header_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .Text && types[node.b].kind != .Any {
		return .Type_Error
	}
	if node.c != engine.NIL_INDEX && node.c >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	headers := resolve_message_headers(running_engine, node.a) or_return
	wanted := engine.resolve_string_operand(running_engine, node.b) or_return
	for name, header_value in headers {
		if strings.equal_fold(name, wanted) {
			return header_value, .None
		}
	}
	if node.c == engine.NIL_INDEX {
		return nil, .None
	}
	return engine.resolve(running_engine, node.c)
}

// Resolves a message node and returns its "headers" dictionary.
@(private)
resolve_message_headers :: proc(running_engine: ^engine.Engine, index: u32) -> (headers: map[string]engine.Value, error: engine.Run_Error) {
	subject := engine.resolve(running_engine, index) or_return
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

verify_http_header_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
