package workspace

// The workspace implementation of the App data capability. Each proc casts
// the capability's user pointer back to the open workspace and answers in
// the engine's vocabulary — Data_Resource, Data_Field, Data_Record, and
// Data_Error. This file is the whole seam between the engine's contract and
// the SQLite-backed layer; a different store swaps this file, nothing else.

import "../engine"

data_bridge :: proc(open_workspace: ^Workspace) -> engine.Data {
	return {
		user = open_workspace,
		resource_create = proc(user: rawptr, name: string) -> (engine.Data_Resource, engine.Data_Error) {
			resource, error := define_resource((^Workspace)(user), name)
			return {uuid = resource.uuid, name = resource.name}, data_error(error)
		},
		resource_get = proc(user: rawptr, resource_uuid: engine.Uuid) -> (engine.Data_Resource, []engine.Data_Field, engine.Data_Error) {
			open_workspace := (^Workspace)(user)
			resource, found := resource_by_uuid(open_workspace, resource_uuid)
			if !found {
				return {}, nil, .Unknown_Resource
			}
			fields := make([dynamic]engine.Data_Field, context.temp_allocator)
			for field in fields_of(open_workspace, resource.id) {
				append(&fields, data_field(field))
			}
			return {uuid = resource.uuid, name = resource.name}, fields[:], .None
		},
		resource_find = proc(user: rawptr) -> ([]engine.Data_Resource, engine.Data_Error) {
			resources := make([dynamic]engine.Data_Resource, context.temp_allocator)
			for resource in list_resources((^Workspace)(user)) {
				append(&resources, engine.Data_Resource{uuid = resource.uuid, name = resource.name})
			}
			return resources[:], .None
		},
		resource_rename = proc(user: rawptr, resource_uuid: engine.Uuid, name: string) -> engine.Data_Error {
			return data_error(rename_resource((^Workspace)(user), resource_uuid, name))
		},
		resource_delete = proc(user: rawptr, resource_uuid: engine.Uuid) -> engine.Data_Error {
			return data_error(delete_resource((^Workspace)(user), resource_uuid))
		},
		field_create = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			name: string,
			type: string,
			required: bool,
		) -> (
			engine.Data_Field,
			engine.Data_Error,
		) {
			field_type, known := field_type_from_platform_name(type)
			if !known {
				return {}, .Wrong_Type
			}
			field, error := define_field((^Workspace)(user), resource_uuid, name, field_type, required)
			return data_field(field), data_error(error)
		},
		field_rename = proc(user: rawptr, field_uuid: engine.Uuid, name: string) -> engine.Data_Error {
			return data_error(rename_field((^Workspace)(user), field_uuid, name))
		},
		field_change_type = proc(user: rawptr, field_uuid: engine.Uuid, type: string) -> engine.Data_Error {
			field_type, known := field_type_from_platform_name(type)
			if !known {
				return .Wrong_Type
			}
			return data_error(change_field_type((^Workspace)(user), field_uuid, field_type))
		},
		field_delete = proc(user: rawptr, field_uuid: engine.Uuid) -> engine.Data_Error {
			return data_error(delete_field((^Workspace)(user), field_uuid))
		},
		index_create = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			name: string,
			fields: []string,
		) -> (
			engine.Uuid,
			engine.Data_Error,
		) {
			index, error := define_index((^Workspace)(user), resource_uuid, name, fields)
			return index.uuid, data_error(error)
		},
		index_delete = proc(user: rawptr, index_uuid: engine.Uuid) -> engine.Data_Error {
			return data_error(delete_index((^Workspace)(user), index_uuid))
		},
		record_create = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			values: map[string]engine.Value,
		) -> (
			engine.Uuid,
			engine.Data_Error,
		) {
			record_uuid, error := create_record((^Workspace)(user), resource_uuid, values)
			return record_uuid, data_error(error)
		},
		record_get = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			record_uuid: engine.Uuid,
		) -> (
			map[string]engine.Value,
			engine.Data_Error,
		) {
			values, error := get_record((^Workspace)(user), resource_uuid, record_uuid)
			return values, data_error(error)
		},
		record_find = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			query: engine.Data_Query,
		) -> (
			[]engine.Data_Record,
			engine.Data_Error,
		) {
			filter, filter_error := query_from_data(query)
			if filter_error != .None {
				return nil, filter_error
			}
			found, error := find_records((^Workspace)(user), resource_uuid, filter)
			if error != .None {
				return nil, data_error(error)
			}
			records := make([dynamic]engine.Data_Record, context.temp_allocator)
			for record in found {
				append(&records, engine.Data_Record{uuid = record.uuid, values = record.values})
			}
			return records[:], .None
		},
		record_update = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			record_uuid: engine.Uuid,
			changes: map[string]engine.Value,
		) -> engine.Data_Error {
			return data_error(update_record((^Workspace)(user), resource_uuid, record_uuid, changes))
		},
		record_delete = proc(user: rawptr, resource_uuid: engine.Uuid, record_uuid: engine.Uuid) -> engine.Data_Error {
			return data_error(delete_record((^Workspace)(user), resource_uuid, record_uuid))
		},
		record_count = proc(user: rawptr, resource_uuid: engine.Uuid) -> (i64, engine.Data_Error) {
			count, error := count_records((^Workspace)(user), resource_uuid)
			return count, data_error(error)
		},
		record_lint = proc(
			user: rawptr,
			resource_uuid: engine.Uuid,
			query: engine.Data_Query,
		) -> (
			scans: bool,
			error: engine.Data_Error,
		) {
			filter, filter_error := query_from_data(query)
			if filter_error != .None {
				return false, filter_error
			}
			linted, lint_error := lint_query((^Workspace)(user), resource_uuid, filter)
			return linted, data_error(lint_error)
		},
	}
}

@(private = "file")
data_error :: proc(error: Operation_Error) -> engine.Data_Error {
	switch error {
	case .None:
		return .None
	case .Duplicate_Resource:
		return .Duplicate_Resource
	case .Unknown_Resource:
		return .Unknown_Resource
	case .Duplicate_Field:
		return .Duplicate_Field
	case .Unknown_Field:
		return .Unknown_Field
	case .Missing_Required:
		return .Missing_Required
	case .Wrong_Type:
		return .Wrong_Type
	case .Unknown_Record:
		return .Unknown_Record
	case .Duplicate_Index:
		return .Duplicate_Index
	case .Unknown_Index:
		return .Unknown_Index
	case .Unsupported_Conversion:
		return .Unsupported_Conversion
	case .Conversion_Failed:
		return .Conversion_Failed
	case .Statement_Failed:
		return .Storage_Failed
	}
	return .Storage_Failed
}

@(private = "file")
data_field :: proc(field: Field) -> engine.Data_Field {
	return {uuid = field.uuid, name = field.name, type = platform_name_of_field_type(field.type), required = field.required}
}

@(private = "file")
field_type_from_platform_name :: proc(name: string) -> (type: Field_Type, known: bool) {
	switch name {
	case "text":
		return .Text, true
	case "toggle":
		return .Toggle, true
	case "number":
		return .Number, true
	}
	return .Text, false
}

@(private = "file")
platform_name_of_field_type :: proc(type: Field_Type) -> string {
	switch type {
	case .Text:
		return "text"
	case .Toggle:
		return "toggle"
	case .Number:
		return "number"
	}
	return "text"
}

@(private = "file")
query_from_data :: proc(query: engine.Data_Query) -> (filter: Query, error: engine.Data_Error) {
	conditions := make([dynamic]Condition, context.temp_allocator)
	for condition in query.conditions {
		comparison, known := comparison_from_name(condition.comparison)
		if !known {
			return {}, .Wrong_Type
		}
		append(&conditions, Condition{field = condition.field, comparison = comparison, value = condition.value})
	}
	return Query {
			conditions = conditions[:],
			order_by = query.order_by,
			descending = query.descending,
			limit = query.limit,
			offset = query.offset,
		},
		.None
}

@(private = "file")
comparison_from_name :: proc(name: string) -> (comparison: Comparison, known: bool) {
	switch name {
	case "equal":
		return .Equal, true
	case "not_equal":
		return .Not_Equal, true
	case "less":
		return .Less, true
	case "less_or_equal":
		return .Less_Or_Equal, true
	case "greater":
		return .Greater, true
	case "greater_or_equal":
		return .Greater_Or_Equal, true
	}
	return .Equal, false
}
