package collection

// get — value: any component, path: text or list component, fallback?:
// any component — walks a dot-notation path ("body.0.type") or a list of
// text/number segments (for keys that contain dots) into the value.
// Dictionary steps take text segments; list steps take numeric segments
// (or numeric text). Any miss along the way — wrong shape, absent key,
// index out of bounds — resolves the fallback, or null without one:
// misses are data, and the guard components verify. Operands: value,
// path, then the fallback when authored.

import "core:encoding/json"
import "core:strconv"
import "core:strings"

import "../../schema"
import "../../engine"

schema_collection_get := schema.Schema {
	id          = .Get,
	name        = "get",
	description = "Reads the value at a path inside a dictionary or list.",
	input       = {
		{name = "value", description = "The value to read into.", shape = .Component, produces = {kind = .Any}},
		{name = "path", description = "Dot-notation text, or a list of text and number segments.", shape = .Component, produces = {kind = .Any}},
		{name = "fallback", description = "Resolved when the path misses.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_collection_get,
	compile     = compile_collection_get,
	typecheck   = typecheck_collection_get,
	resolve     = resolve_collection_get,
	verify      = verify_collection_get,
	pure        = true,
}

validate_collection_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_collection_get)
	return {type = {kind = .Any}}
}

compile_collection_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	segments := schema.field(builder, object, "path")
	if fallback, present := schema.optional_field(builder, object, "fallback"); present {
		return schema.push(builder, schema_collection_get.id, engine.node_operand(value), engine.node_operand(segments), engine.node_operand(fallback))
	}
	return schema.push(builder, schema_collection_get.id, engine.node_operand(value), engine.node_operand(segments))
}

typecheck_collection_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count != 2 && node.count != 3 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	_ = engine.node_ref(operands[0]) or_return
	path := engine.node_ref(operands[1]) or_return
	path_kind := types[path].kind
	if path_kind != .Text && path_kind != .List && path_kind != .Any {
		return .Type_Error
	}
	if node.count == 3 {
		_ = engine.node_ref(operands[2]) or_return
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	subject := engine.resolve_operand(running_engine, operands[0]) or_return
	path_value := engine.resolve_operand(running_engine, operands[1]) or_return

	segments: []engine.Value
	switch source in path_value {
	case string:
		parts := strings.split(source, ".", context.temp_allocator)
		listed := make([]engine.Value, len(parts), context.temp_allocator)
		for part, position in parts {
			listed[position] = part
		}
		segments = listed
	case []engine.Value:
		segments = source
	case bool, f64, map[string]engine.Value:
		return nil, .Type_Mismatch
	case:
		return nil, .Type_Mismatch
	}

	current := subject
	for segment in segments {
		stepped, found := step_into(current, segment)
		if !found {
			if len(operands) < 3 {
				return nil, .None
			}
			return engine.resolve_operand(running_engine, operands[2])
		}
		current = stepped
	}
	return current, .None
}

@(private)
step_into :: proc(current: engine.Value, segment: engine.Value) -> (stepped: engine.Value, found: bool) {
	switch place in current {
	case map[string]engine.Value:
		name, segment_is_text := segment.(string)
		if !segment_is_text {
			return nil, false
		}
		value, present := place[name]
		return value, present
	case []engine.Value:
		position, resolved := element_position(segment, len(place))
		if !resolved {
			return nil, false
		}
		return place[position], true
	case bool, f64, string:
		return nil, false
	}
	return nil, false
}

@(private)
element_position :: proc(segment: engine.Value, count: int) -> (position: int, resolved: bool) {
	switch index in segment {
	case f64:
		position = int(index)
	case string:
		parsed, parse_ok := strconv.parse_int(index)
		if !parse_ok {
			return 0, false
		}
		position = parsed
	case bool, []engine.Value, map[string]engine.Value:
		return 0, false
	case:
		return 0, false
	}
	return position, position >= 0 && position < count
}

verify_collection_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Any)
}
