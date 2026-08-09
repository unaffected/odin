package resource

// Helpers the resource tasks share. Identities cross the task boundary
// only as canonical uuid text.

import "../../engine"

@(private)
resolve_uuid_operand :: proc(
	running_engine: ^engine.Engine,
	operand: u32,
) -> (
	uuid: engine.Uuid,
	error: engine.Run_Error,
) {
	text := engine.resolve_string_operand(running_engine, operand) or_return
	parsed, parses := engine.parse_uuid(text)
	if !parses {
		return {}, .Data_Failed
	}
	return parsed, .None
}

@(private)
field_output :: proc(field: engine.Data_Field) -> engine.Value {
	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(field.uuid)
	output["name"] = field.name
	output["kind"] = field.type
	output["required"] = field.required
	return output
}

@(private)
identity_output :: proc(found: engine.Data_Resource) -> map[string]engine.Value {
	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(found.uuid)
	output["name"] = found.name
	return output
}
