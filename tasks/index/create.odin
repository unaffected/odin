package index

// index.create — resource: text task (uuid), name: text task, fields: list
// task of field names — creates a real storage index over the named fields
// and outputs {uuid, name}. This is the answer to record.find linting as a
// scan: the author defines the index, queries stop scanning.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_index_create := schema.Schema {
	id          = .Index_Create,
	name        = "index.create",
	description = "Creates an index over a resource's fields; outputs its identity.",
	input       = {
		{name = "resource", description = "The uuid of the resource to index.", shape = .Task, produces = {kind = .Text}},
		{name = "name", description = "The index's display name.", shape = .Task, produces = {kind = .Text}},
		{name = "fields", description = "The field names the index covers, in order.", shape = .Task, produces = {kind = .List}},
	},
	output      = {kind = .Dictionary},
	validate    = validate_index_create,
	compile     = compile_index_create,
	typecheck   = typecheck_index_create,
	resolve     = resolve_index_create,
	verify      = verify_index_create,
	pure        = false,
}

validate_index_create :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_index_create)
	return {type = {kind = .Dictionary}}
}

compile_index_create :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	name := schema.field(builder, object, "name")
	fields := schema.field(builder, object, "fields")
	return schema.push(
		builder,
		schema_index_create.id,
		engine.node_operand(resource),
		engine.node_operand(name),
		engine.node_operand(fields),
	)
}

typecheck_index_create :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 3) or_return
	resource := engine.node_ref(operands[0]) or_return
	name := engine.node_ref(operands[1]) or_return
	fields := engine.node_ref(operands[2]) or_return
	if types[resource].kind != .Text && types[resource].kind != .Any {
		return .Type_Error
	}
	if types[name].kind != .Text && types[name].kind != .Any {
		return .Type_Error
	}
	if types[fields].kind != .List && types[fields].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Dictionary}
	return .None
}

resolve_index_create :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_text := engine.resolve_string_operand(running_engine, operands[0]) or_return
	resource_uuid, resource_parses := engine.parse_uuid(resource_text)
	if !resource_parses {
		return nil, .Data_Failed
	}
	name := engine.resolve_string_operand(running_engine, operands[1]) or_return

	fields_value := engine.resolve_operand(running_engine, operands[2]) or_return
	field_list, is_list := fields_value.([]engine.Value)
	if !is_list {
		return nil, .Type_Mismatch
	}
	field_names := make([]string, len(field_list), context.temp_allocator)
	for element, position in field_list {
		field_name, is_text := element.(string)
		if !is_text {
			return nil, .Data_Failed
		}
		field_names[position] = field_name
	}

	data := running_engine.app.data
	if data.index_create == nil {
		return nil, .Missing_Capability
	}
	index_uuid, create_error := data.index_create(data.user, resource_uuid, name, field_names)
	if create_error != .None {
		return nil, .Data_Failed
	}

	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(index_uuid)
	output["name"] = name
	return output, .None
}

verify_index_create :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
