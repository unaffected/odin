package index

// index.delete — index: text task (uuid) — drops the index from storage and
// metadata in one transaction. Outputs null.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_index_delete := schema.Schema {
	id          = .Index_Delete,
	name        = "index.delete",
	description = "Deletes an index; outputs null.",
	input       = {
		{name = "index", description = "The uuid of the index to delete.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Null},
	validate    = validate_index_delete,
	compile     = compile_index_delete,
	typecheck   = typecheck_index_delete,
	resolve     = resolve_index_delete,
	verify      = verify_index_delete,
	pure        = false,
}

validate_index_delete :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_index_delete)
	return {type = {kind = .Null}}
}

compile_index_delete :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	target := schema.field(builder, object, "index")
	return schema.push(builder, schema_index_delete.id, engine.node_operand(target))
}

typecheck_index_delete :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Null}
	return .None
}

resolve_index_delete :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	index_text := engine.resolve_string_operand(running_engine, operands[0]) or_return
	index_uuid, parses := engine.parse_uuid(index_text)
	if !parses {
		return nil, .Data_Failed
	}

	data := running_engine.app.data
	if data.index_delete == nil {
		return nil, .Missing_Capability
	}
	if data.index_delete(data.user, index_uuid) != .None {
		return nil, .Data_Failed
	}
	return nil, .None
}

verify_index_delete :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Null)
}
