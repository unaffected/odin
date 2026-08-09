package codec

// json_parse — text: text component, fallback?: any component — parses
// JSON text into a value. Parsing is a codec, not an HTTP feature: webhook
// payloads, files, and response bodies all pass through here. Unparseable
// text resolves the fallback, or fails the run without one. node.a = text,
// node.b = fallback.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_codec_json_parse := schema.Schema {
	id          = .Json_Parse,
	name        = "json_parse",
	description = "Parses JSON text into a value.",
	input       = {
		{name = "text", description = "The JSON text to parse.", shape = .Component, produces = {kind = .Text}},
		{name = "fallback", description = "Resolved when the text is not valid JSON.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_codec_json_parse,
	compile     = compile_codec_json_parse,
	typecheck   = typecheck_codec_json_parse,
	resolve     = resolve_codec_json_parse,
	verify      = verify_codec_json_parse,
	pure        = true,
}

validate_codec_json_parse :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_codec_json_parse)
	return {type = {kind = .Any}}
}

compile_codec_json_parse :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	text := schema.field(builder, object, "text")
	if fallback, present := schema.optional_field(builder, object, "fallback"); present {
		return schema.push(builder, schema_codec_json_parse.id, engine.node_operand(text), engine.node_operand(fallback))
	}
	return schema.push(builder, schema_codec_json_parse.id, engine.node_operand(text))
}

typecheck_codec_json_parse :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand_with_optional(program, node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_codec_json_parse :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	text := engine.resolve_string_operand(running_engine, operands[0]) or_return
	document, parse_error := json.parse_string(text, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	if parse_error != .None {
		if len(operands) < 2 {
			return nil, .Parse_Failed
		}
		return engine.resolve_operand(running_engine, operands[1])
	}
	return json_to_value(document), .None
}

// Converts a parsed json.Value tree into a engine Value, temp-allocated
// like every other resolution result.
@(private)
json_to_value :: proc(document: json.Value) -> engine.Value {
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
		elements := make([]engine.Value, len(content), context.temp_allocator)
		for element, position in content {
			elements[position] = json_to_value(element)
		}
		return elements
	case json.Object:
		entries := make(map[string]engine.Value, allocator = context.temp_allocator)
		for name, element in content {
			entries[name] = json_to_value(element)
		}
		return entries
	}
	return nil
}

verify_codec_json_parse :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
