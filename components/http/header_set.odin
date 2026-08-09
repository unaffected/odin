package http

// header_set — message, name, value components — outputs a new message
// value with the header set: a functional update that works on requests
// and responses alike. Names normalize to lowercase, and any existing
// header whose name matches case-insensitively is replaced. node.a =
// message, node.b = name, node.c = value.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_http_header_set := schema.Schema {
	id          = .Header_Set,
	name        = "header_set",
	description = "Outputs a copy of a request or response with a header set.",
	input       = {
		{name = "message", description = "The request or response dictionary.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name; stored lowercase.", shape = .Component, produces = {kind = .Text}},
		{name = "value", description = "The header value.", shape = .Component, produces = {kind = .Text}},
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

validate_http_header_set :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_header_set)
	return {type = {kind = .Any}}
}

compile_http_header_set :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.field(builder, object, "message")
	name := schema.field(builder, object, "name")
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_http_header_set.id, a = message, b = name, c = value})
}

typecheck_http_header_set :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .Text && types[node.b].kind != .Any {
		return .Type_Error
	}
	if types[node.c].kind != .Text && types[node.c].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_set :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	subject := engine.resolve(running_engine, node.a) or_return
	message, message_is_dictionary := subject.(map[string]engine.Value)
	if !message_is_dictionary {
		return nil, .Type_Mismatch
	}
	name := engine.resolve_string_operand(running_engine, node.b) or_return
	value := engine.resolve_string_operand(running_engine, node.c) or_return

	updated := make(map[string]engine.Value, allocator = context.temp_allocator)
	for property, property_value in message {
		updated[property] = property_value
	}
	headers := make(map[string]engine.Value, allocator = context.temp_allocator)
	if headers_value, headers_present := message["headers"]; headers_present && headers_value != nil {
		existing, headers_are_object := headers_value.(map[string]engine.Value)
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

verify_http_header_set :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
