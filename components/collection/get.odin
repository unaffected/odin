package collection

// get — value: any component, path: string or array component, fallback?:
// any component — walks a dot-notation path ("body.0.type") or an array of
// string/number segments (for keys that contain dots) into the value.
// Object steps take string segments; array steps take numeric segments
// (or numeric text). Any miss along the way — wrong shape, absent key,
// index out of bounds — resolves the fallback, or null without one:
// misses are data, and the guard components verify. node.a = value,
// node.b = path, node.c = fallback.

import "core:encoding/json"
import "core:strconv"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_collection_get := blueprint.Specification {
	id          = .Get,
	name        = "get",
	description = "Reads the value at a path inside an object or array.",
	input       = {
		{name = "value", description = "The value to read into.", shape = .Component, produces = {kind = .Any}},
		{name = "path", description = "A dot-notation string, or an array of string and number segments.", shape = .Component, produces = {kind = .Any}},
		{name = "fallback", description = "Resolved when the path misses.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_collection_get,
	compile     = compile_collection_get,
	typecheck   = typecheck_collection_get,
	resolve     = resolve_collection_get,
	verify      = verify_collection_get,
	pure        = true,
	layout      = .Two_Optional,
}

validate_collection_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_collection_get)
	return {type = {kind = .Any}}
}

compile_collection_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	segments := blueprint.emit_field(builder, object, "path")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_collection_get.id, a = value, b = segments, c = fallback})
}

typecheck_collection_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	path_kind := types[node.b].kind
	if path_kind != .String && path_kind != .Array && path_kind != .Any {
		return .Type_Error
	}
	if node.c != machine.NIL_INDEX && node.c >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, node.a) or_return
	path_value := machine.resolve(running_machine, node.b) or_return

	segments: []machine.Value
	switch source in path_value {
	case string:
		parts := strings.split(source, ".", context.temp_allocator)
		listed := make([]machine.Value, len(parts), context.temp_allocator)
		for part, position in parts {
			listed[position] = part
		}
		segments = listed
	case []machine.Value:
		segments = source
	case bool, f64, map[string]machine.Value:
		return nil, .Type_Mismatch
	case:
		return nil, .Type_Mismatch
	}

	current := subject
	for segment in segments {
		stepped, found := step_into(current, segment)
		if !found {
			if node.c == machine.NIL_INDEX {
				return nil, .None
			}
			return machine.resolve(running_machine, node.c)
		}
		current = stepped
	}
	return current, .None
}

@(private)
step_into :: proc(current: machine.Value, segment: machine.Value) -> (stepped: machine.Value, found: bool) {
	switch place in current {
	case map[string]machine.Value:
		name, segment_is_text := segment.(string)
		if !segment_is_text {
			return nil, false
		}
		value, present := place[name]
		return value, present
	case []machine.Value:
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
element_position :: proc(segment: machine.Value, count: int) -> (position: int, resolved: bool) {
	switch index in segment {
	case f64:
		position = int(index)
	case string:
		parsed, parse_ok := strconv.parse_int(index)
		if !parse_ok {
			return 0, false
		}
		position = parsed
	case bool, []machine.Value, map[string]machine.Value:
		return 0, false
	case:
		return 0, false
	}
	return position, position >= 0 && position < count
}

verify_collection_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
