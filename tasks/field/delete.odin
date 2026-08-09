package field

// field.delete — field: text task (uuid) — drops the field, its stored
// values, and any index that referenced it, in one transaction. Outputs
// null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_field_delete := schema.Schema {
	id          = .Field_Delete,
	name        = "field.delete",
	description = "Deletes a field and its stored values; outputs null.",
	input       = {
		{name = "field", description = "The uuid of the field to delete.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Null},
	validate    = validate_field_delete,
	compile     = compile_field_delete,
	typecheck   = typecheck_field_delete,
	resolve     = resolve_field_delete,
	verify      = verify_field_delete,
	pure        = false,
}

validate_field_delete :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_field_delete)
	return {type = {kind = .Null}}
}

compile_field_delete :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	target := schema.field(builder, object, "field")
	return schema.push(builder, schema_field_delete.id, engine.node_operand(target))
}

typecheck_field_delete :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Null}
	return .None
}

resolve_field_delete :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	field_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	data := running_engine.app.data
	if data.field_delete == nil {
		return nil, .Missing_Capability
	}
	if data.field_delete(data.user, field_uuid) != .None {
		return nil, .Data_Failed
	}
	return nil, .None
}

verify_field_delete :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
