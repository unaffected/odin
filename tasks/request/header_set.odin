package request

// header_set — message, name, value tasks — outputs a new message
// value with the header set: a functional update that works on requests
// and responses alike. Names normalize to lowercase, and any existing
// header whose name matches case-insensitively is replaced. node.a =
// message, node.b = name, node.c = value.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_request_header_set := schema.Schema {
	id          = .Header_Set,
	name        = "request.header_set",
	description = "Outputs a copy of a request or response with a header set.",
	input       = {
		{name = "message", description = "The request or response dictionary.", shape = .Task, produces = {kind = .Any}},
		{name = "name", description = "The header name; stored lowercase.", shape = .Task, produces = {kind = .Text}},
		{name = "value", description = "The header value.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Any},
	validate    = validate_request_header_set,
	compile     = compile_request_header_set,
	typecheck   = typecheck_request_header_set,
	resolve     = resolve_request_header_set,
	verify      = verify_request_header_set,
	pure        = true,
}

validate_request_header_set :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_request_header_set)
	return {type = {kind = .Any}}
}

compile_request_header_set :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	message := schema.field(builder, object, "message")
	name := schema.field(builder, object, "name")
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_request_header_set.id, engine.node_operand(message), engine.node_operand(name), engine.node_operand(value))
}

typecheck_request_header_set :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 3) or_return
	_ = engine.node_ref(operands[0]) or_return
	name := engine.node_ref(operands[1]) or_return
	value := engine.node_ref(operands[2]) or_return
	if types[name].kind != .Text && types[name].kind != .Any {
		return .Type_Error
	}
	if types[value].kind != .Text && types[value].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_request_header_set :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	subject := engine.resolve_operand(running_engine, operands[0]) or_return
	message, message_is_dictionary := subject.(map[string]engine.Value)
	if !message_is_dictionary {
		return nil, .Type_Mismatch
	}
	name := engine.resolve_string_operand(running_engine, operands[1]) or_return
	value := engine.resolve_string_operand(running_engine, operands[2]) or_return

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

verify_request_header_set :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
