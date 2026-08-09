package field

// field.create — resource: text task (the resource's uuid), name: text
// task, kind: "text"|"toggle"|"number", required?: toggle literal — adds a
// typed field to a resource and outputs {uuid, name, kind, required}.
// Impure: the app's data capability performs the schema change. Operands
// are (resource node, name node, kind text ref, required immediate).

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_field_create := schema.Schema {
	id          = .Field_Create,
	name        = "field.create",
	description = "Adds a typed field to a resource; outputs the field's identity.",
	input       = {
		{name = "resource", description = "The uuid of the resource to extend.", shape = .Task, produces = {kind = .Text}},
		{name = "name", description = "The field's display name.", shape = .Task, produces = {kind = .Text}},
		{name = "kind", description = "The field's value kind.", shape = .Choice, choices = {"text", "toggle", "number"}},
		{name = "required", description = "Whether every record must carry a value; false when absent.", shape = .Toggle_Literal, requirement = .Optional},
	},
	output      = {kind = .Dictionary},
	validate    = validate_field_create,
	compile     = compile_field_create,
	typecheck   = typecheck_field_create,
	resolve     = resolve_field_create,
	verify      = verify_field_create,
	pure        = false,
}

@(private)
identity_type :: proc() -> engine.Type {
	properties := make([]engine.Property, 4, context.temp_allocator)
	properties[0] = {name = "kind", type = {kind = .Text}}
	properties[1] = {name = "name", type = {kind = .Text}}
	properties[2] = {name = "required", type = {kind = .Toggle}}
	properties[3] = {name = "uuid", type = {kind = .Text}}
	return {kind = .Dictionary, properties = properties}
}

validate_field_create :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_field_create)
	return {type = identity_type()}
}

compile_field_create :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	name := schema.field(builder, object, "name")
	kind := schema.intern(builder, schema.text_of(object, "kind"))
	required := schema.toggle_of(object, "required")
	return schema.push(
		builder,
		schema_field_create.id,
		engine.node_operand(resource),
		engine.node_operand(name),
		engine.text_operand(kind),
		engine.immediate_operand(required ? 1 : 0),
	)
}

typecheck_field_create :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 4) or_return
	resource := engine.node_ref(operands[0]) or_return
	name := engine.node_ref(operands[1]) or_return
	if types[resource].kind != .Text && types[resource].kind != .Any {
		return .Type_Error
	}
	if types[name].kind != .Text && types[name].kind != .Any {
		return .Type_Error
	}
	kind := engine.text_ref(operands[2]) or_return
	switch program.strings[kind] {
	case "text", "toggle", "number":
	case:
		return .Type_Error
	}
	required := engine.immediate(operands[3]) or_return
	if required > 1 {
		return .Invalid_Toggle
	}
	types[index] = identity_type()
	return .None
}

resolve_field_create :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_text := engine.resolve_string_operand(running_engine, operands[0]) or_return
	name := engine.resolve_string_operand(running_engine, operands[1]) or_return
	kind := engine.operand_text(running_engine, operands[2]) or_return
	required := engine.operand_payload(operands[3]) != 0

	resource_uuid, resource_parses := engine.parse_uuid(resource_text)
	if !resource_parses {
		return nil, .Data_Failed
	}

	data := running_engine.app.data
	if data.field_create == nil {
		return nil, .Missing_Capability
	}
	created, create_error := data.field_create(data.user, resource_uuid, name, kind, required)
	if create_error != .None {
		return nil, .Data_Failed
	}

	output := make(map[string]engine.Value, context.temp_allocator)
	output["uuid"] = engine.format_uuid(created.uuid)
	output["name"] = created.name
	output["kind"] = created.type
	output["required"] = created.required
	return output, .None
}

verify_field_create :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}
