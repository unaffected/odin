package field

// Helpers the field tasks share. A field definition crosses the task
// boundary as {uuid, name, kind, required}, identities as canonical uuid
// text. Fields are read through the resource's definition — the App
// contract has no narrower read, which keeps its surface small.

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
fields_of_resource :: proc(
	running_engine: ^engine.Engine,
	resource_uuid: engine.Uuid,
) -> (
	fields: []engine.Data_Field,
	error: engine.Run_Error,
) {
	data := running_engine.app.data
	if data.resource_get == nil {
		return nil, .Missing_Capability
	}
	_, found, get_error := data.resource_get(data.user, resource_uuid)
	if get_error != .None {
		return nil, .Data_Failed
	}
	return found, .None
}
