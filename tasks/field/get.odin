package field

// field.get — resource, field: text tasks (uuids) — outputs one field
// definition {uuid, name, kind, required}.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_field_get := schema.Schema {
	id          = .Field_Get,
	name        = "field.get",
	description = "Fetches one field definition from a resource.",
	input       = {
		{name = "resource", description = "The uuid of the resource to read.", shape = .Task, produces = {kind = .Text}},
		{name = "field", description = "The uuid of the field to fetch.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_field_get,
	compile     = compile_field_get,
	typecheck   = typecheck_field_get,
	resolve     = resolve_field_get,
	verify      = verify_field_get,
	pure        = false,
}

validate_field_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_field_get)
	return {type = {kind = .Dictionary}}
}

compile_field_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	target := schema.field(builder, object, "field")
	return schema.push(builder, schema_field_get.id, engine.node_operand(resource), engine.node_operand(target))
}

typecheck_field_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = {kind = .Dictionary}
	return .None
}

resolve_field_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	field_uuid := resolve_uuid_operand(running_engine, operands[1]) or_return

	fields := fields_of_resource(running_engine, resource_uuid) or_return
	for field in fields {
		if field.uuid == field_uuid {
			return field_output(field), .None
		}
	}
	return nil, .Data_Failed
}

verify_field_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
