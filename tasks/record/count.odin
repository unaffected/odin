package record

// record.count — resource: text task (uuid) — outputs how many records the
// resource holds, as a number.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_count := schema.Schema {
	id          = .Record_Count,
	name        = "record.count",
	description = "Counts a resource's records; outputs the count.",
	input       = {
		{name = "resource", description = "The uuid of the resource to count.", shape = .Task, produces = {kind = .Text}},
	},
	output      = {kind = .Number},
	validate    = validate_record_count,
	compile     = compile_record_count,
	typecheck   = typecheck_record_count,
	resolve     = resolve_record_count,
	verify      = verify_record_count,
	pure        = false,
}

validate_record_count :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_count)
	return {type = {kind = .Number}}
}

compile_record_count :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	return schema.push(builder, schema_record_count.id, engine.node_operand(resource))
}

typecheck_record_count :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_record_count :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	data := running_engine.app.data
	if data.record_count == nil {
		return nil, .Missing_Capability
	}
	count, count_error := data.record_count(data.user, resource_uuid)
	if count_error != .None {
		return nil, .Data_Failed
	}
	return f64(count), .None
}

verify_record_count :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
