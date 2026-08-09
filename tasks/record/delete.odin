package record

// record.delete — resource, record: text tasks (uuids) — deletes one
// record. Outputs null. Deleting an unknown record is a data failure.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_delete := schema.Schema {
	id          = .Record_Delete,
	name        = "record.delete",
	description = "Deletes one record by uuid; outputs null.",
	input       = {
		{name = "resource", description = "The uuid of the resource to write.", shape = .Task, produces = {kind = .Text}},
		{name = "record", description = "The uuid of the record to delete.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Null},
	validate    = validate_record_delete,
	compile     = compile_record_delete,
	typecheck   = typecheck_record_delete,
	resolve     = resolve_record_delete,
	verify      = verify_record_delete,
	pure        = false,
}

validate_record_delete :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_delete)
	return {type = {kind = .Null}}
}

compile_record_delete :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	record := schema.field(builder, object, "record")
	return schema.push(builder, schema_record_delete.id, engine.node_operand(resource), engine.node_operand(record))
}

typecheck_record_delete :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = {kind = .Null}
	return .None
}

resolve_record_delete :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	record_uuid := resolve_uuid_operand(running_engine, operands[1]) or_return

	data := running_engine.app.data
	if data.record_delete == nil {
		return nil, .Missing_Capability
	}
	if data.record_delete(data.user, resource_uuid, record_uuid) != .None {
		return nil, .Data_Failed
	}
	return nil, .None
}

verify_record_delete :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
