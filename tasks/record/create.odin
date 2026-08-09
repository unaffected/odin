package record

// record.create — resource: text task (the resource's uuid), values:
// dictionary task — inserts a record and outputs {uuid, values} as stored.
// The engine generates the identity; the app's data capability owns
// storage and enforces the resource's field rules.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_create := schema.Schema {
	id          = .Record_Create,
	name        = "record.create",
	description = "Inserts a record into a resource; outputs the stored record.",
	input       = {
		{name = "resource", description = "The uuid of the resource to insert into.", shape = .Task, produces = {kind = .Text}},
		{name = "values", description = "The field values, keyed by field name.", shape = .Task, produces = {kind = .Dictionary}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_record_create,
	compile     = compile_record_create,
	typecheck   = typecheck_record_create,
	resolve     = resolve_record_create,
	verify      = verify_record_create,
	pure        = false,
}

validate_record_create :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_create)
	return {type = record_type()}
}

compile_record_create :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	values := schema.field(builder, object, "values")
	return schema.push(builder, schema_record_create.id, engine.node_operand(resource), engine.node_operand(values))
}

typecheck_record_create :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	resource := engine.node_ref(operands[0]) or_return
	values := engine.node_ref(operands[1]) or_return
	if types[resource].kind != .Text && types[resource].kind != .Any {
		return .Type_Error
	}
	if types[values].kind != .Dictionary && types[values].kind != .Any {
		return .Type_Error
	}
	types[index] = record_type()
	return .None
}

resolve_record_create :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	values_value := engine.resolve_operand(running_engine, operands[1]) or_return
	values, is_dictionary := values_value.(map[string]engine.Value)
	if !is_dictionary {
		return nil, .Type_Mismatch
	}

	data := running_engine.app.data
	if data.record_create == nil || data.record_get == nil {
		return nil, .Missing_Capability
	}
	record_uuid, create_error := data.record_create(data.user, resource_uuid, values)
	if create_error != .None {
		return nil, .Data_Failed
	}
	stored, get_error := data.record_get(data.user, resource_uuid, record_uuid)
	if get_error != .None {
		return nil, .Data_Failed
	}

	return record_output(record_uuid, stored), .None
}

verify_record_create :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
