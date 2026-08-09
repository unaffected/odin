package http

// request_send — request: a Request-shaped object component — performs the
// exchange through the host and outputs a Response-shaped object:
// {"status": number, "headers": object, "body": string}. Transport failure
// is a run error; a non-2xx status is data the author guards. The body
// stays a raw string — json_parse is explicit. node.a = request.
//
// The canonical message shapes, plain object values on purpose (the same
// components will read an inbound server request seeded into context):
//
//   Request:  {"method": string, "url": string, "headers": object, "body": null|string}
//   Response: {"status": number, "headers": object, "body": string}

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_http_request_send := schema.Schema {
	id          = .Request_Send,
	name        = "request_send",
	description = "Sends an HTTP request value through the host and outputs the response value.",
	input       = {{name = "request", description = "The request object: method, url, headers, body.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Any},
	validate    = validate_http_request_send,
	compile     = compile_http_request_send,
	typecheck   = typecheck_http_request_send,
	resolve     = resolve_http_request_send,
	verify      = verify_http_request_send,
	pure        = false,
	layout      = .One,
}

validate_http_request_send :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_send)
	return {type = {kind = .Any}}
}

compile_http_request_send :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	request := schema.field(builder, object, "request")
	return schema.push(builder, {kind = schema_http_request_send.id, a = request})
}

typecheck_http_request_send :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_http_request_send :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	subject := engine.resolve(running_engine, node.a) or_return
	message, message_is_object := subject.(map[string]engine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}

	method, method_is_text := message["method"].(string)
	url, url_is_text := message["url"].(string)
	if !method_is_text || !url_is_text {
		return nil, .Type_Mismatch
	}

	headers := make(map[string]string, allocator = context.temp_allocator)
	if headers_value, headers_present := message["headers"]; headers_present && headers_value != nil {
		header_entries, headers_are_object := headers_value.(map[string]engine.Value)
		if !headers_are_object {
			return nil, .Type_Mismatch
		}
		for name, header_value in header_entries {
			text, header_is_text := header_value.(string)
			if !header_is_text {
				return nil, .Type_Mismatch
			}
			headers[name] = text
		}
	}

	body := ""
	if body_value, body_present := message["body"]; body_present && body_value != nil {
		text, body_is_text := body_value.(string)
		if !body_is_text {
			return nil, .Type_Mismatch
		}
		body = text
	}

	host := running_engine.host
	if host.request == nil {
		return nil, .Effect_Failed
	}
	status, response_headers, response_body, answered := host.request(host.user, method, url, headers, body)
	if !answered {
		return nil, .Effect_Failed
	}

	header_values := make(map[string]engine.Value, allocator = context.temp_allocator)
	for name, header_value in response_headers {
		header_values[name] = header_value
	}
	response := make(map[string]engine.Value, allocator = context.temp_allocator)
	response["status"] = f64(status)
	response["headers"] = header_values
	response["body"] = response_body
	return response, .None
}

verify_http_request_send :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	response, response_is_object := result.(map[string]engine.Value)
	if !response_is_object {
		return .Invalid_Output
	}
	if _, status_is_number := response["status"].(f64); !status_is_number {
		return .Invalid_Output
	}
	return .None
}
