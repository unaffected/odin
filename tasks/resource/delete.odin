package resource

// resource.delete — resource: text task (uuid) — drops the resource, its
// records, and its metadata in one transaction. Outputs null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_resource_delete := schema.Schema {
	id          = .Resource_Delete,
	name        = "resource.delete",
	description = "Deletes a resource and every one of its records; outputs null.",
	input       = {
		{name = "resource", description = "The uuid of the resource to delete.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Null},
	validate    = validate_resource_delete,
	compile     = compile_resource_delete,
	typecheck   = typecheck_resource_delete,
	resolve     = resolve_resource_delete,
	verify      = verify_resource_delete,
	pure        = false,
}

validate_resource_delete :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_resource_delete)
	return {type = {kind = .Null}}
}

compile_resource_delete :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	return schema.push(builder, schema_resource_delete.id, engine.node_operand(resource))
}

typecheck_resource_delete :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Null}
	return .None
}

resolve_resource_delete :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	data := running_engine.app.data
	if data.resource_delete == nil {
		return nil, .Missing_Capability
	}
	if data.resource_delete(data.user, resource_uuid) != .None {
		return nil, .Data_Failed
	}
	return nil, .None
}

verify_resource_delete :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
