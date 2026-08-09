package resource

// resource.update — resource: text task (uuid), name: text task — renames
// a resource. Metadata only, never DDL. Outputs the updated identity.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_resource_update := schema.Schema {
	id          = .Resource_Update,
	name        = "resource.update",
	description = "Renames a resource; outputs the updated identity.",
	input       = {
		{name = "resource", description = "The uuid of the resource to rename.", shape = .Task, produces = {kind = .Text}},
		{name = "name", description = "The new display name.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_resource_update,
	compile     = compile_resource_update,
	typecheck   = typecheck_resource_update,
	resolve     = resolve_resource_update,
	verify      = verify_resource_update,
	pure        = false,
}

validate_resource_update :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_resource_update)
	return {type = {kind = .Dictionary}}
}

compile_resource_update :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	name := schema.field(builder, object, "name")
	return schema.push(builder, schema_resource_update.id, engine.node_operand(resource), engine.node_operand(name))
}

typecheck_resource_update :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operands(program, node, index, types) or_return
	types[index] = {kind = .Dictionary}
	return .None
}

resolve_resource_update :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	name := engine.resolve_string_operand(running_engine, operands[1]) or_return

	data := running_engine.app.data
	if data.resource_rename == nil {
		return nil, .Missing_Capability
	}
	if data.resource_rename(data.user, resource_uuid, name) != .None {
		return nil, .Data_Failed
	}

	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(resource_uuid)
	output["name"] = name
	return output, .None
}

verify_resource_update :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
