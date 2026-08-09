package resource

// resource.find — no inputs — lists every resource in the workspace as
// {uuid, name} dictionaries, in definition order.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_resource_find := schema.Schema {
	id          = .Resource_Find,
	name        = "resource.find",
	description = "Lists every resource in the workspace.",
	input       = {},
	output      = {kind = .List},
	validate    = validate_resource_find,
	compile     = compile_resource_find,
	typecheck   = typecheck_resource_find,
	resolve     = resolve_resource_find,
	verify      = verify_resource_find,
	pure        = false,
}

validate_resource_find :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_resource_find)
	return {type = {kind = .List}}
}

compile_resource_find :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_resource_find.id)
}

typecheck_resource_find :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	_ = engine.expect_operands(program, node, 0) or_return
	types[index] = {kind = .List}
	return .None
}

resolve_resource_find :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	data := running_engine.app.data
	if data.resource_find == nil {
		return nil, .Missing_Capability
	}
	found, find_error := data.resource_find(data.user)
	if find_error != .None {
		return nil, .Data_Failed
	}

	resources := make([]engine.Value, len(found), context.temp_allocator)
	for listed, position in found {
		resources[position] = identity_output(listed)
	}
	return resources, .None
}

verify_resource_find :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .List)
}
