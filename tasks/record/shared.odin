package record

// Helpers every record task shares. A record crosses the task boundary as
// {uuid: text, values: dictionary} — canonical uuid text outside, never an
// internal identifier.

import "../../engine"

// Resolves a text operand and requires canonical uuid text.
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
record_output :: proc(uuid: engine.Uuid, values: map[string]engine.Value) -> engine.Value {
	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(uuid)
	output["values"] = values
	return output
}

@(private)
record_type :: proc() -> engine.Type {
	properties := make([]engine.Property, 2, context.temp_allocator)
	properties[0] = {name = "uuid", type = {kind = .Text}}
	properties[1] = {name = "values", type = {kind = .Dictionary}}
	return {kind = .Dictionary, properties = properties}
}
