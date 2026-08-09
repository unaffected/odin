package resource

// resource.create — name: text task — defines a new resource in the
// workspace and outputs its identity {uuid, name}. Impure: the app's data
// capability owns storage. The uuid in the output is canonical text — the
// only identity shape that ever leaves the platform.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_resource_create := schema.Schema {
	id          = .Resource_Create,
	name        = "resource.create",
	description = "Defines a new resource in the workspace; outputs its identity.",
	input       = {
		{name = "name", description = "The resource's display name.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_resource_create,
	compile     = compile_resource_create,
	typecheck   = typecheck_resource_create,
	resolve     = resolve_resource_create,
	verify      = verify_resource_create,
	pure        = false,
}

@(private)
identity_type :: proc() -> engine.Type {
	properties := make([]engine.Property, 2, context.temp_allocator)
	properties[0] = {name = "name", type = {kind = .Text}}
	properties[1] = {name = "uuid", type = {kind = .Text}}
	return {kind = .Dictionary, properties = properties}
}

validate_resource_create :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_resource_create)
	return {type = identity_type()}
}

compile_resource_create :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	name := schema.field(builder, object, "name")
	return schema.push(builder, schema_resource_create.id, engine.node_operand(name))
}

typecheck_resource_create :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = identity_type()
	return .None
}

resolve_resource_create :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	name := engine.resolve_string_operand(running_engine, operands[0]) or_return

	data := running_engine.app.data
	if data.resource_create == nil {
		return nil, .Missing_Capability
	}
	created, create_error := data.resource_create(data.user, name)
	if create_error != .None {
		return nil, .Data_Failed
	}

	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(created.uuid)
	output["name"] = created.name
	return output, .None
}

verify_resource_create :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
