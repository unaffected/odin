package record

// record.find — resource: text task (uuid); conditions?: list task of
// {field, comparison, value} dictionaries; order_by?, descending?, limit?,
// offset?: literals — queries a resource and outputs a list of records.
// Conditions compile to bound SQL parameters below the App line; user
// values are data, never SQL. Operands are (resource node, conditions node
// — a null literal when absent, order_by text ref, descending immediate,
// limit immediate, offset immediate).

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_record_find := schema.Schema {
	id          = .Record_Find,
	name        = "record.find",
	description = "Queries a resource's records; outputs the matching list.",
	input       = {
		{name = "resource", description = "The uuid of the resource to query.", shape = .Task, produces = {kind = .Text}},
		{name = "conditions", description = "Conditions as {field, comparison, value} dictionaries, all required to hold.", shape = .Task, produces = {kind = .List}, requirement = .Optional},
		{name = "order_by", description = "The field to order by; creation order when absent.", shape = .Text_Literal, requirement = .Optional},
		{name = "descending", description = "Whether to order descending.", shape = .Toggle_Literal, requirement = .Optional},
		{name = "limit", description = "At most this many records; every record when absent.", shape = .Number_Literal, requirement = .Optional},
		{name = "offset", description = "Skip this many records first.", shape = .Number_Literal, requirement = .Optional},
	},
	output      = {kind = .List},
	validate    = validate_record_find,
	compile     = compile_record_find,
	typecheck   = typecheck_record_find,
	resolve     = resolve_record_find,
	verify      = verify_record_find,
	pure        = false,
}

validate_record_find :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_record_find)
	return {type = {kind = .List}}
}

compile_record_find :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.field(builder, object, "resource")
	conditions, has_conditions := schema.optional_field(builder, object, "conditions")
	if !has_conditions {
		conditions = schema.push(builder, .Null)
	}
	order_name := ""
	if _, present := object["order_by"]; present {
		order_name = schema.text_of(object, "order_by")
	}
	order_by := schema.intern(builder, order_name)
	descending := schema.toggle_of(object, "descending")
	limit := schema.number_of(object, "limit")
	offset := schema.number_of(object, "offset")
	return schema.push(
		builder,
		schema_record_find.id,
		engine.node_operand(resource),
		engine.node_operand(conditions),
		engine.text_operand(order_by),
		engine.immediate_operand(descending ? 1 : 0),
		engine.immediate_operand(u32(limit)),
		engine.immediate_operand(u32(offset)),
	)
}

typecheck_record_find :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 6) or_return
	resource := engine.node_ref(operands[0]) or_return
	if types[resource].kind != .Text && types[resource].kind != .Any {
		return .Type_Error
	}
	conditions := engine.node_ref(operands[1]) or_return
	#partial switch types[conditions].kind {
	case .List, .Null, .Any:
	case:
		return .Type_Error
	}
	_ = engine.text_ref(operands[2]) or_return
	descending := engine.immediate(operands[3]) or_return
	if descending > 1 {
		return .Invalid_Toggle
	}
	_ = engine.immediate(operands[4]) or_return
	_ = engine.immediate(operands[5]) or_return
	types[index] = {kind = .List}
	return .None
}

resolve_record_find :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource_uuid := resolve_uuid_operand(running_engine, operands[0]) or_return

	conditions_value := engine.resolve_operand(running_engine, operands[1]) or_return
	conditions := make([dynamic]engine.Data_Condition, context.temp_allocator)
	if conditions_value != nil {
		condition_list, is_list := conditions_value.([]engine.Value)
		if !is_list {
			return nil, .Type_Mismatch
		}
		for element in condition_list {
			condition, is_dictionary := element.(map[string]engine.Value)
			if !is_dictionary {
				return nil, .Data_Failed
			}
			field_name, has_field := condition["field"].(string)
			comparison, has_comparison := condition["comparison"].(string)
			if !has_field || !has_comparison {
				return nil, .Data_Failed
			}
			append(&conditions, engine.Data_Condition{field = field_name, comparison = comparison, value = condition["value"]})
		}
	}

	order_by := engine.operand_text(running_engine, operands[2]) or_return
	query := engine.Data_Query {
		conditions = conditions[:],
		order_by   = order_by,
		descending = engine.operand_payload(operands[3]) != 0,
		limit      = int(engine.operand_payload(operands[4])),
		offset     = int(engine.operand_payload(operands[5])),
	}

	data := running_engine.app.data
	if data.record_find == nil {
		return nil, .Missing_Capability
	}
	found, find_error := data.record_find(data.user, resource_uuid, query)
	if find_error != .None {
		return nil, .Data_Failed
	}

	records := make([]engine.Value, len(found), context.temp_allocator)
	for stored, position in found {
		records[position] = record_output(stored.uuid, stored.values)
	}
	return records, .None
}

verify_record_find :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .List)
}
