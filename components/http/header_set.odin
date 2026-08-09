package http

// header_set — message, name, value components — outputs a new message
// value with the header set: a functional update that works on requests
// and responses alike. Names normalize to lowercase, and any existing
// header whose name matches case-insensitively is replaced. node.a =
// message, node.b = name, node.c = value.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_http_header_set := blueprint.Specification {
	id          = .Header_Set,
	name        = "header_set",
	description = "Outputs a copy of a request or response with a header set.",
	input       = {
		{name = "message", description = "The request or response object.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name; stored lowercase.", shape = .Component, produces = {kind = .String}},
		{name = "value", description = "The header value.", shape = .Component, produces = {kind = .String}},
	},
	output      = {kind = .Any},
	validate    = validate_http_header_set,
	compile     = compile_http_header_set,
	typecheck   = typecheck_http_header_set,
	resolve     = resolve_http_header_set,
	verify      = verify_http_header_set,
	pure        = true,
	layout      = .Three,
}

validate_http_header_set :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_header_set)
	return {type = {kind = .Any}}
}

compile_http_header_set :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	message := blueprint.emit_field(builder, object, "message")
	name := blueprint.emit_field(builder, object, "name")
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_http_header_set.id, a = message, b = name, c = value})
}

typecheck_http_header_set :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .String && types[node.b].kind != .Any {
		return .Type_Error
	}
	if types[node.c].kind != .String && types[node.c].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_set :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, node.a) or_return
	message, message_is_object := subject.(map[string]machine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}
	name := machine.resolve_string_operand(running_machine, node.b) or_return
	value := machine.resolve_string_operand(running_machine, node.c) or_return

	updated := make(map[string]machine.Value, allocator = context.temp_allocator)
	for property, property_value in message {
		updated[property] = property_value
	}
	headers := make(map[string]machine.Value, allocator = context.temp_allocator)
	if headers_value, headers_present := message["headers"]; headers_present && headers_value != nil {
		existing, headers_are_object := headers_value.(map[string]machine.Value)
		if !headers_are_object {
			return nil, .Type_Mismatch
		}
		for header_name, header_value in existing {
			if strings.equal_fold(header_name, name) {
				continue
			}
			headers[header_name] = header_value
		}
	}
	headers[strings.to_lower(name, context.temp_allocator)] = value
	updated["headers"] = headers
	return updated, .None
}

verify_http_header_set :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Object)
}
