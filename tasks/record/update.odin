package record

// record.update — resource, record: text tasks (uuids), values: dictionary
// task — updates the named fields of one record and outputs the stored
// record {uuid, values}. Field rules (existence, kinds, required) hold
// exactly as on creation.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_update := schema.Schema {
	id          = .Record_Update,
	name        = "record.update",
	description = "Updates fields of one record; outputs the stored record.",
	input       = {
		{name = "resource", description = "The uuid of the resource to write.", shape = .Task, produces = {kind = .Text}},
		{name = "record", description = "The uuid of the record to update.", shape = .Task, produces = {kind = .Text}},
		{name = "values", description = "The field values to change, keyed by field name.", shape = .Task, produces = {kind = .Dictionary}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_record_update,
	compile     = compile_record_update,
	typecheck   = typecheck_record_update,
	resolve     = resolve_record_update,
	verify      = verify_record_update,
	pure        = false,
}

validate_record_update :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_update)
	return {type = record_type()}
}

compile_record_update :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	record := schema.field(builder, object, "record")
	values := schema.field(builder, object, "values")
	return schema.push(
		builder,
		schema_record_update.id,
		engine.node_operand(resource),
		engine.node_operand(record),
		engine.node_operand(values),
	)
}

typecheck_record_update :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 3) or_return
	resource := engine.node_ref(operands[0]) or_return
	record := engine.node_ref(operands[1]) or_return
	values := engine.node_ref(operands[2]) or_return
	if types[resource].kind != .Text && types[resource].kind != .Any {
		return .Type_Error
	}
	if types[record].kind != .Text && types[record].kind != .Any {
		return .Type_Error
	}
	if types[values].kind != .Dictionary && types[values].kind != .Any {
		return .Type_Error
	}
	types[index] = record_type()
	return .None
}

resolve_record_update :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	record_uuid := resolve_uuid_operand(running_engine, operands[1]) or_return
	values_value := engine.resolve_operand(running_engine, operands[2]) or_return
	values, is_dictionary := values_value.(map[string]engine.Value)
	if !is_dictionary {
		return nil, .Type_Mismatch
	}

	data := running_engine.app.data
	if data.record_update == nil || data.record_get == nil {
		return nil, .Missing_Capability
	}
	if data.record_update(data.user, resource_uuid, record_uuid, values) != .None {
		return nil, .Data_Failed
	}
	stored, get_error := data.record_get(data.user, resource_uuid, record_uuid)
	if get_error != .None {
		return nil, .Data_Failed
	}

	return record_output(record_uuid, stored), .None
}

verify_record_update :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
