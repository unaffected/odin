package resource

// resource.get — resource: text task (uuid) — outputs the definition:
// {uuid, name, fields: [{uuid, name, kind, required}, ...]}.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_resource_get := schema.Schema {
	id          = .Resource_Get,
	name        = "resource.get",
	description = "Fetches a resource's definition: identity and every field.",
	input       = {
		{name = "resource", description = "The uuid of the resource to fetch.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_resource_get,
	compile     = compile_resource_get,
	typecheck   = typecheck_resource_get,
	resolve     = resolve_resource_get,
	verify      = verify_resource_get,
	pure        = false,
}

validate_resource_get :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_resource_get)
	return {type = {kind = .Dictionary}}
}

compile_resource_get :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	return schema.push(builder, schema_resource_get.id, engine.node_operand(resource))
}

typecheck_resource_get :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Dictionary}
	return .None
}

resolve_resource_get :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	data := running_engine.app.data
	if data.resource_get == nil {
		return nil, .Missing_Capability
	}
	found, fields, get_error := data.resource_get(data.user, resource_uuid)
	if get_error != .None {
		return nil, .Data_Failed
	}

	field_list := make([]engine.Value, len(fields), context.temp_allocator)
	for field, position in fields {
		field_list[position] = field_output(field)
	}
	output := identity_output(found)
	output["fields"] = field_list
	return output, .None
}

verify_resource_get :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
