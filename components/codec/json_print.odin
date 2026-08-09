package codec

// json_print — value: any component — writes a value as JSON text.
// Deterministic: object keys are sorted, and non-finite numbers (which
// JSON cannot express) print as null. node.a = value.

import "core:encoding/json"
import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_codec_json_print := blueprint.Specification {
	id          = .Json_Print,
	name        = "json_print",
	description = "Writes a value as JSON text.",
	input       = {{name = "value", description = "The value to write.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .String},
	validate    = validate_codec_json_print,
	compile     = compile_codec_json_print,
	typecheck   = typecheck_codec_json_print,
	resolve     = resolve_codec_json_print,
	verify      = verify_codec_json_print,
	pure        = true,
	layout      = .One,
}

validate_codec_json_print :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_codec_json_print)
	return {type = {kind = .String}}
}

compile_codec_json_print :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_codec_json_print.id, a = value})
}

typecheck_codec_json_print :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .String}
	return .None
}

resolve_codec_json_print :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve(running_machine, node.a) or_return
	builder := strings.builder_make(context.temp_allocator)
	write_json(&builder, value)
	return strings.to_string(builder), .None
}

@(private)
write_json :: proc(builder: ^strings.Builder, value: machine.Value) {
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
	case []machine.Value:
		strings.write_byte(builder, '[')
		for element, position in content {
			if position > 0 {
				strings.write_byte(builder, ',')
			}
			write_json(builder, element)
		}
		strings.write_byte(builder, ']')
	case map[string]machine.Value:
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

verify_codec_json_print :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
