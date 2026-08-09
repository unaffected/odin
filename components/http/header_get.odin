package http

// header_get — message: a Request- or Response-shaped object component,
// name: string component, fallback?: any component — reads a header,
// matching names case-insensitively (the reason this is not plain get).
// A missing header resolves the fallback, or null. A message without an
// object-shaped "headers" property is a run error — unlike get's misses,
// the message shape is this domain's contract. node.a = message,
// node.b = name, node.c = fallback.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_http_header_get := blueprint.Specification {
	id          = .Header_Get,
	name        = "header_get",
	description = "Reads a header from a request or response, case-insensitively.",
	input       = {
		{name = "message", description = "The request or response object.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name.", shape = .Component, produces = {kind = .String}},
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

validate_http_header_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_header_get)
	return {type = {kind = .Any}}
}

compile_http_header_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	message := blueprint.emit_field(builder, object, "message")
	name := blueprint.emit_field(builder, object, "name")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_http_header_get.id, a = message, b = name, c = fallback})
}

typecheck_http_header_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .String && types[node.b].kind != .Any {
		return .Type_Error
	}
	if node.c != machine.NIL_INDEX && node.c >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	headers := resolve_message_headers(running_machine, node.a) or_return
	wanted := machine.resolve_string_operand(running_machine, node.b) or_return
	for name, header_value in headers {
		if strings.equal_fold(name, wanted) {
			return header_value, .None
		}
	}
	if node.c == machine.NIL_INDEX {
		return nil, .None
	}
	return machine.resolve(running_machine, node.c)
}

// Resolves a message node and returns its "headers" object.
@(private)
resolve_message_headers :: proc(running_machine: ^machine.Machine, index: u32) -> (headers: map[string]machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, index) or_return
	message, message_is_object := subject.(map[string]machine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}
	headers_value, headers_present := message["headers"]
	if !headers_present || headers_value == nil {
		return nil, .Type_Mismatch
	}
	entries, headers_are_object := headers_value.(map[string]machine.Value)
	if !headers_are_object {
		return nil, .Type_Mismatch
	}
	return entries, .None
}

verify_http_header_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
