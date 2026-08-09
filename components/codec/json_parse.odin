package codec

// json_parse — text: string component, fallback?: any component — parses
// JSON text into a value. Parsing is a codec, not an HTTP feature: webhook
// payloads, files, and response bodies all pass through here. Unparseable
// text resolves the fallback, or fails the run without one. node.a = text,
// node.b = fallback.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_codec_json_parse := blueprint.Specification {
	id          = .Json_Parse,
	name        = "json_parse",
	description = "Parses JSON text into a value.",
	input       = {
		{name = "text", description = "The JSON text to parse.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the text is not valid JSON.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_codec_json_parse,
	compile     = compile_codec_json_parse,
	typecheck   = typecheck_codec_json_parse,
	resolve     = resolve_codec_json_parse,
	verify      = verify_codec_json_parse,
	pure        = true,
	layout      = .One_Optional,
}

validate_codec_json_parse :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_codec_json_parse)
	return {type = {kind = .Any}}
}

compile_codec_json_parse :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	text := blueprint.emit_field(builder, object, "text")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_codec_json_parse.id, a = text, b = fallback})
}

typecheck_codec_json_parse :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operand_with_optional(node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_codec_json_parse :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	text := machine.resolve_string_operand(running_machine, node.a) or_return
	document, parse_error := json.parse_string(text, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	if parse_error != .None {
		if node.b == machine.NIL_INDEX {
			return nil, .Parse_Failed
		}
		return machine.resolve(running_machine, node.b)
	}
	return json_to_value(document), .None
}

// Converts a parsed json.Value tree into a machine Value, temp-allocated
// like every other resolution result.
@(private)
json_to_value :: proc(document: json.Value) -> machine.Value {
	#partial switch content in document {
	case json.Boolean:
		return bool(content)
	case json.Integer:
		return f64(content)
	case json.Float:
		return f64(content)
	case json.String:
		return string(content)
	case json.Array:
		elements := make([]machine.Value, len(content), context.temp_allocator)
		for element, position in content {
			elements[position] = json_to_value(element)
		}
		return elements
	case json.Object:
		entries := make(map[string]machine.Value, allocator = context.temp_allocator)
		for name, element in content {
			entries[name] = json_to_value(element)
		}
		return entries
	}
	return nil
}

verify_codec_json_parse :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
