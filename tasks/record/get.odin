package record

// record.get — resource, record: text tasks (uuids) — fetches one record
// and outputs {uuid, values}. An unknown identity is a data failure, not a
// silent null: an author who expects absence guards with record.find.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_get := schema.Schema {
	id          = .Record_Get,
	name        = "record.get",
	description = "Fetches one record by uuid; outputs the stored record.",
	input       = {
		{name = "resource", description = "The uuid of the resource to read.", shape = .Task, produces = {kind = .Text}},
		{name = "record", description = "The uuid of the record to fetch.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_record_get,
	compile     = compile_record_get,
	typecheck   = typecheck_record_get,
	resolve     = resolve_record_get,
	verify      = verify_record_get,
	pure        = false,
}

validate_record_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_get)
	return {type = record_type()}
}

compile_record_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	record := schema.field(builder, object, "record")
	return schema.push(builder, schema_record_get.id, engine.node_operand(resource), engine.node_operand(record))
}

typecheck_record_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = record_type()
	return .None
}

resolve_record_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	record_uuid := resolve_uuid_operand(running_engine, operands[1]) or_return

	data := running_engine.app.data
	if data.record_get == nil {
		return nil, .Missing_Capability
	}
	stored, get_error := data.record_get(data.user, resource_uuid, record_uuid)
	if get_error != .None {
		return nil, .Data_Failed
	}

	return record_output(record_uuid, stored), .None
}

verify_record_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
