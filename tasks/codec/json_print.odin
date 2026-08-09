package codec

// json_print — value: any task — writes a value as JSON text.
// Deterministic: object keys are sorted, and non-finite numbers (which
// JSON cannot express) print as null. node.a = value.

import "core:encoding/json"
import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

import "../../schema"
import "../../engine"

schema_codec_json_print := schema.Schema {
	id          = .Json_Print,
	name        = "codec.json_print",
	description = "Writes a value as JSON text.",
	input       = {{name = "value", description = "The value to write.", shape = .Task, produces = {kind = .Any}}},
	output      = {kind = .Text},
	validate    = validate_codec_json_print,
	compile     = compile_codec_json_print,
	typecheck   = typecheck_codec_json_print,
	resolve     = resolve_codec_json_print,
	verify      = verify_codec_json_print,
	pure        = true,
}

validate_codec_json_print :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_codec_json_print)
	return {type = {kind = .Text}}
}

compile_codec_json_print :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_codec_json_print.id, engine.node_operand(value))
}

typecheck_codec_json_print :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Text}
	return .None
}

resolve_codec_json_print :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	return print_json(value), .None
}

// Renders a value as compact JSON text. The same encoder the codec.json_print
// task uses, exposed for callers outside a running program (the CLI's --json).
print_json :: proc(value: engine.Value, allocator := context.temp_allocator) -> string {
	builder := strings.builder_make(allocator)
	write_json(&builder, value)
	return strings.to_string(builder)
}

@(private)
write_json :: proc(builder: ^strings.Builder, value: engine.Value) {
	switch content in value {
	case bool:
		strings.write_string(builder, content ? "true" : "false")
	case f64:
		if math.is_nan(content) || math.is_inf(content) {
			strings.write_string(builder, "null")
			return
		}
		buffer: [32]u8
		printed := strconv.write_float(buffer[:], content, 'g', -1, 64)
		if len(printed) > 0 && printed[0] == '+' {
			printed = printed[1:]
		}
		strings.write_string(builder, printed)
	case string:
		write_json_text(builder, content)
	case []engine.Value:
		strings.write_byte(builder, '[')
		for element, position in content {
			if position > 0 {
				strings.write_byte(builder, ',')
			}
			write_json(builder, element)
		}
		strings.write_byte(builder, ']')
	case map[string]engine.Value:
		names := make([dynamic]string, 0, len(content), context.temp_allocator)
		for name in content {
			append(&names, name)
		}
		slice.sort(names[:])
		strings.write_byte(builder, '{')
		for name, position in names {
			if position > 0 {
				strings.write_byte(builder, ',')
			}
			write_json_text(builder, name)
			strings.write_byte(builder, ':')
			write_json(builder, content[name])
		}
		strings.write_byte(builder, '}')
	case:
		strings.write_string(builder, "null")
	}
}

@(private)
write_json_text :: proc(builder: ^strings.Builder, text: string) {
	strings.write_byte(builder, '"')
	for character in transmute([]u8)text {
		switch character {
		case '"':
			strings.write_string(builder, "\\\"")
		case '\\':
			strings.write_string(builder, "\\\\")
		case '\n':
			strings.write_string(builder, "\\n")
		case '\r':
			strings.write_string(builder, "\\r")
		case '\t':
			strings.write_string(builder, "\\t")
		case:
			if character < 0x20 {
				buffer: [8]u8
				strings.write_string(builder, "\\u00")
				escaped := strconv.write_int(buffer[:], i64(character), 16)
				if len(escaped) == 1 {
					strings.write_byte(builder, '0')
				}
				strings.write_string(builder, escaped)
			} else {
				strings.write_byte(builder, character)
			}
		}
	}
	strings.write_byte(builder, '"')
}

verify_codec_json_print :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Text)
}
