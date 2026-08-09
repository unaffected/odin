package field

// field.update — field: text task (uuid); name?: text task; kind?:
// "text"|"toggle"|"number" — renames a field (metadata only) and/or
// changes its kind (a copy-rebuild that either converts every stored value
// or changes nothing). Outputs null. Operands are (field node, name node —
// a null literal when absent, kind text ref — empty when absent).

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_field_update := schema.Schema {
	id          = .Field_Update,
	name        = "field.update",
	description = "Renames a field and/or changes its kind; outputs null.",
	input       = {
		{name = "field", description = "The uuid of the field to update.", shape = .Task, produces = {kind = .Text}},
		{name = "name", description = "The new display name; unchanged when absent.", shape = .Task, produces = {kind = .Text}, requirement = .Optional},
		{name = "kind", description = "The new value kind; unchanged when absent.", shape = .Choice, choices = {"text", "toggle", "number"}, requirement = .Optional},
	},
	output      = {kind = .Null},
	validate    = validate_field_update,
	compile     = compile_field_update,
	typecheck   = typecheck_field_update,
	resolve     = resolve_field_update,
	verify      = verify_field_update,
	pure        = false,
}

validate_field_update :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_field_update)
	return {type = {kind = .Null}}
}

compile_field_update :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	target := schema.field(builder, object, "field")
	name, has_name := schema.optional_field(builder, object, "name")
	if !has_name {
		name = schema.push(builder, .Null)
	}
	kind_name := ""
	if _, present := object["kind"]; present {
		kind_name = schema.text_of(object, "kind")
	}
	kind := schema.intern(builder, kind_name)
	return schema.push(
		builder,
		schema_field_update.id,
		engine.node_operand(target),
		engine.node_operand(name),
		engine.text_operand(kind),
	)
}

typecheck_field_update :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 3) or_return
	target := engine.node_ref(operands[0]) or_return
	if types[target].kind != .Text && types[target].kind != .Any {
		return .Type_Error
	}
	name := engine.node_ref(operands[1]) or_return
	#partial switch types[name].kind {
	case .Text, .Null, .Any:
	case:
		return .Type_Error
	}
	kind := engine.text_ref(operands[2]) or_return
	switch program.strings[kind] {
	case "", "text", "toggle", "number":
	case:
		return .Type_Error
	}
	types[index] = {kind = .Null}
	return .None
}

resolve_field_update :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	field_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return
	name_value := engine.resolve_operand(running_engine, operands[1]) or_return
	kind := engine.operand_text(running_engine, operands[2]) or_return

	data := running_engine.app.data

	if name_value != nil {
		name, is_text := name_value.(string)
		if !is_text {
			return nil, .Type_Mismatch
		}
		if data.field_rename == nil {
			return nil, .Missing_Capability
		}
		if data.field_rename(data.user, field_uuid, name) != .None {
			return nil, .Data_Failed
		}
	}

	if kind != "" {
		if data.field_change_type == nil {
			return nil, .Missing_Capability
		}
		if data.field_change_type(data.user, field_uuid, kind) != .None {
			return nil, .Data_Failed
		}
	}

	return nil, .None
}

verify_field_update :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
