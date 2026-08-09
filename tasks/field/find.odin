package field

// field.find — resource: text task (uuid) — lists a resource's field
// definitions in definition order.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_field_find := schema.Schema {
	id          = .Field_Find,
	name        = "field.find",
	description = "Lists every field of a resource.",
	input       = {
		{name = "resource", description = "The uuid of the resource to read.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .List},
	validate    = validate_field_find,
	compile     = compile_field_find,
	typecheck   = typecheck_field_find,
	resolve     = resolve_field_find,
	verify      = verify_field_find,
	pure        = false,
}

validate_field_find :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_field_find)
	return {type = {kind = .List}}
}

compile_field_find :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	return schema.push(builder, schema_field_find.id, engine.node_operand(resource))
}

typecheck_field_find :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .List}
	return .None
}

resolve_field_find :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	fields := fields_of_resource(running_engine, resource_uuid) or_return
	output := make([]engine.Value, len(fields), context.temp_allocator)
	for field, position in fields {
		output[position] = field_output(field)
	}
	return output, .None
}

verify_field_find :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .List)
}
