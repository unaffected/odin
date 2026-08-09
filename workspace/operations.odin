package workspace

// The operations the resource, field, and record components adapt onto.
// Everything here speaks display names and engine Values; the SQL below is
// generated over stable internal names (t_<id>, c_<id>), so a rename is a
// metadata edit and never DDL.
//
// Two identities per row: the rowid (internal, free, what foreign keys use)
// and a UUIDv7 (the only identity that leaves the platform). Results are
// allocated in context.temp_allocator, following engine.Value.

import "core:fmt"
import "core:strings"

import "../engine"
import "../sqlite"

Field_Type :: enum {
	Text,
	Toggle,
	Number,
}

Resource :: struct {
	id:   i64,
	uuid: engine.Uuid,
	name: string,
}

Field :: struct {
	id:          i64,
	uuid:        engine.Uuid,
	resource_id: i64,
	name:        string,
	type:        Field_Type,
	required:    bool,
}

Record :: struct {
	uuid:   engine.Uuid,
	values: map[string]engine.Value,
}

Operation_Error :: enum {
	None,
	Duplicate_Resource,
	Unknown_Resource,
	Duplicate_Field,
	Unknown_Field,
	Missing_Required,
	Wrong_Type,
	Unknown_Record,
	Duplicate_Index,
	Unknown_Index,
	Unsupported_Conversion,
	Conversion_Failed,
	Statement_Failed,
}

define_resource :: proc(open_workspace: ^Workspace, name: string) -> (resource: Resource, error: Operation_Error) {
	connection := open_workspace.connection

	if resource_name_taken(connection, name) {
		return {}, .Duplicate_Resource
	}

	identifier := engine.generate_uuid()

	if !sqlite.execute(connection, "BEGIN") {
		return {}, .Statement_Failed
	}

	insert, insert_prepared := sqlite.prepare(connection, "INSERT INTO workspace_resource (uuid, name) VALUES (?, ?)")
	if !insert_prepared {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}
	sqlite.bind_blob(insert, 1, ([]u8)(identifier[:]))
	sqlite.bind_text(insert, 2, name)
	inserted := sqlite.step(insert) == .Done
	sqlite.finalize(insert)

	table_id := sqlite.last_inserted_row(connection)
	created :=
		inserted &&
		sqlite.execute(
			connection,
			fmt.tprintf("CREATE TABLE t_%d (id INTEGER PRIMARY KEY, uuid BLOB NOT NULL UNIQUE) STRICT", table_id),
		) &&
		sqlite.execute(connection, "COMMIT")
	if !created {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}

	return Resource{id = table_id, uuid = identifier, name = strings.clone(name, context.temp_allocator)}, .None
}

define_field :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	name: string,
	type: Field_Type,
	required: bool,
) -> (
	field: Field,
	error: Operation_Error,
) {
	connection := open_workspace.connection

	resource, resource_found := resource_by_uuid(open_workspace, resource_uuid)
	if !resource_found {
		return {}, .Unknown_Resource
	}
	if field_name_taken(connection, resource.id, name) {
		return {}, .Duplicate_Field
	}

	identifier := engine.generate_uuid()

	if !sqlite.execute(connection, "BEGIN") {
		return {}, .Statement_Failed
	}

	insert, insert_prepared := sqlite.prepare(
		connection,
		"INSERT INTO workspace_field (uuid, resource_id, name, type, required) VALUES (?, ?, ?, ?, ?)",
	)
	if !insert_prepared {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}
	sqlite.bind_blob(insert, 1, ([]u8)(identifier[:]))
	sqlite.bind_integer(insert, 2, resource.id)
	sqlite.bind_text(insert, 3, name)
	sqlite.bind_text(insert, 4, field_type_name(type))
	sqlite.bind_integer(insert, 5, required ? 1 : 0)
	inserted := sqlite.step(insert) == .Done
	sqlite.finalize(insert)

	column_id := sqlite.last_inserted_row(connection)
	added :=
		inserted &&
		sqlite.execute(
			connection,
			fmt.tprintf("ALTER TABLE t_%d ADD COLUMN c_%d %s", resource.id, column_id, column_type(type)),
		) &&
		sqlite.execute(connection, "COMMIT")
	if !added {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}

	return Field {
			id = column_id,
			uuid = identifier,
			resource_id = resource.id,
			name = strings.clone(name, context.temp_allocator),
			type = type,
			required = required,
		},
		.None
}

create_record :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	values: map[string]engine.Value,
) -> (
	record_uuid: engine.Uuid,
	error: Operation_Error,
) {
	connection := open_workspace.connection

	resource, resource_found := resource_by_uuid(open_workspace, resource_uuid)
	if !resource_found {
		return {}, .Unknown_Resource
	}
	fields := fields_of(open_workspace, resource.id)

	for name, value in values {
		field, field_found := field_named(fields, name)
		if !field_found {
			return {}, .Unknown_Field
		}
		if value != nil && !value_matches(field.type, value) {
			return {}, .Wrong_Type
		}
	}
	for field in fields {
		if field.required && values[field.name] == nil {
			return {}, .Missing_Required
		}
	}

	identifier := engine.generate_uuid()

	sql := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sql, "INSERT INTO t_%d (uuid", resource.id)
	for field in fields {
		fmt.sbprintf(&sql, ", c_%d", field.id)
	}
	fmt.sbprint(&sql, ") VALUES (?")
	for _ in fields {
		fmt.sbprint(&sql, ", ?")
	}
	fmt.sbprint(&sql, ")")

	insert, insert_prepared := sqlite.prepare(connection, strings.to_string(sql))
	if !insert_prepared {
		return {}, .Statement_Failed
	}
	defer sqlite.finalize(insert)

	sqlite.bind_blob(insert, 1, ([]u8)(identifier[:]))
	for field, index in fields {
		bind_value(insert, index + 2, field.type, values[field.name])
	}
	if sqlite.step(insert) != .Done {
		return {}, .Statement_Failed
	}

	return identifier, .None
}

get_record :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	record_uuid: engine.Uuid,
) -> (
	values: map[string]engine.Value,
	error: Operation_Error,
) {
	connection := open_workspace.connection

	resource, resource_found := resource_by_uuid(open_workspace, resource_uuid)
	if !resource_found {
		return nil, .Unknown_Resource
	}
	fields := fields_of(open_workspace, resource.id)

	sql := strings.builder_make(context.temp_allocator)
	fmt.sbprint(&sql, "SELECT id")
	for field in fields {
		fmt.sbprintf(&sql, ", c_%d", field.id)
	}
	fmt.sbprintf(&sql, " FROM t_%d WHERE uuid = ?", resource.id)

	query, query_prepared := sqlite.prepare(connection, strings.to_string(sql))
	if !query_prepared {
		return nil, .Statement_Failed
	}
	defer sqlite.finalize(query)

	identifier := record_uuid
	sqlite.bind_blob(query, 1, ([]u8)(identifier[:]))
	if sqlite.step(query) != .Row {
		return nil, .Unknown_Record
	}

	return read_row_values(query, fields, first_column = 1), .None
}

find_records :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	filter := Query{},
) -> (
	records: []Record,
	error: Operation_Error,
) {
	connection := open_workspace.connection

	resource, resource_found := resource_by_uuid(open_workspace, resource_uuid)
	if !resource_found {
		return nil, .Unknown_Resource
	}
	fields := fields_of(open_workspace, resource.id)

	compiled := compile_query(resource, fields, filter) or_return

	query, query_prepared := sqlite.prepare(connection, compiled.sql)
	if !query_prepared {
		return nil, .Statement_Failed
	}
	defer sqlite.finalize(query)
	bind_compiled(query, compiled)

	found := make([dynamic]Record, context.temp_allocator)
	for sqlite.step(query) == .Row {
		identifier: engine.Uuid
		copy(identifier[:], sqlite.column_blob(query, 0))
		append(
			&found,
			Record{uuid = identifier, values = read_row_values(query, fields, first_column = 1)},
		)
	}

	return found[:], .None
}

@(private)
field_type_name :: proc(type: Field_Type) -> string {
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

@(private)
field_type_from_name :: proc(name: string) -> Field_Type {
	switch name {
	case "toggle":
		return .Toggle
	case "number":
		return .Number
	}
	return .Text
}

@(private)
column_type :: proc(type: Field_Type) -> string {
	switch type {
	case .Text:
		return "TEXT"
	case .Toggle:
		return "INTEGER"
	case .Number:
		return "REAL"
	}
	return "TEXT"
}

@(private)
value_matches :: proc(type: Field_Type, value: engine.Value) -> bool {
	switch type {
	case .Text:
		_, is_text := value.(string)
		return is_text
	case .Toggle:
		_, is_toggle := value.(bool)
		return is_toggle
	case .Number:
		_, is_number := value.(f64)
		return is_number
	}
	return false
}

@(private)
bind_value :: proc(statement: ^sqlite.Statement, index: int, type: Field_Type, value: engine.Value) {
	if value == nil {
		sqlite.bind_null(statement, index)
		return
	}
	switch type {
	case .Text:
		sqlite.bind_text(statement, index, value.(string))
	case .Toggle:
		sqlite.bind_integer(statement, index, value.(bool) ? 1 : 0)
	case .Number:
		sqlite.bind_number(statement, index, value.(f64))
	}
}

@(private = "file")
read_row_values :: proc(query: ^sqlite.Statement, fields: []Field, first_column: int) -> map[string]engine.Value {
	values := make(map[string]engine.Value, context.temp_allocator)
	for field, index in fields {
		column := first_column + index
		if sqlite.column_is_null(query, column) {
			values[field.name] = nil
			continue
		}
		switch field.type {
		case .Text:
			values[field.name] = strings.clone(sqlite.column_text(query, column), context.temp_allocator)
		case .Toggle:
			values[field.name] = sqlite.column_integer(query, column) != 0
		case .Number:
			values[field.name] = sqlite.column_number(query, column)
		}
	}
	return values
}

@(private)
resource_name_taken :: proc(connection: ^sqlite.Connection, name: string) -> bool {
	query, prepared := sqlite.prepare(connection, "SELECT id FROM workspace_resource WHERE name = ?")
	if !prepared {
		return false
	}
	defer sqlite.finalize(query)
	sqlite.bind_text(query, 1, name)
	return sqlite.step(query) == .Row
}

@(private)
field_name_taken :: proc(connection: ^sqlite.Connection, resource_id: i64, name: string) -> bool {
	query, prepared := sqlite.prepare(connection, "SELECT id FROM workspace_field WHERE resource_id = ? AND name = ?")
	if !prepared {
		return false
	}
	defer sqlite.finalize(query)
	sqlite.bind_integer(query, 1, resource_id)
	sqlite.bind_text(query, 2, name)
	return sqlite.step(query) == .Row
}

// Every resource in the workspace, in definition order, allocated in
// context.temp_allocator.
list_resources :: proc(open_workspace: ^Workspace) -> []Resource {
	query, prepared := sqlite.prepare(open_workspace.connection, "SELECT id, uuid, name FROM workspace_resource ORDER BY id")
	if !prepared {
		return nil
	}
	defer sqlite.finalize(query)

	resources := make([dynamic]Resource, context.temp_allocator)
	for sqlite.step(query) == .Row {
		identifier: engine.Uuid
		copy(identifier[:], sqlite.column_blob(query, 1))
		append(
			&resources,
			Resource {
				id = sqlite.column_integer(query, 0),
				uuid = identifier,
				name = strings.clone(sqlite.column_text(query, 2), context.temp_allocator),
			},
		)
	}
	return resources[:]
}

resource_by_uuid :: proc(open_workspace: ^Workspace, resource_uuid: engine.Uuid) -> (resource: Resource, found: bool) {
	identifier := resource_uuid
	query, prepared := sqlite.prepare(open_workspace.connection, "SELECT id, name FROM workspace_resource WHERE uuid = ?")
	if !prepared {
		return {}, false
	}
	defer sqlite.finalize(query)
	sqlite.bind_blob(query, 1, ([]u8)(identifier[:]))
	if sqlite.step(query) != .Row {
		return {}, false
	}
	return Resource {
			id = sqlite.column_integer(query, 0),
			uuid = resource_uuid,
			name = strings.clone(sqlite.column_text(query, 1), context.temp_allocator),
		},
		true
}

// Every field of a resource in definition order, allocated in
// context.temp_allocator.
fields_of :: proc(open_workspace: ^Workspace, resource_id: i64) -> []Field {
	query, prepared := sqlite.prepare(
		open_workspace.connection,
		"SELECT id, uuid, name, type, required FROM workspace_field WHERE resource_id = ? ORDER BY id",
	)
	if !prepared {
		return nil
	}
	defer sqlite.finalize(query)
	sqlite.bind_integer(query, 1, resource_id)

	fields := make([dynamic]Field, context.temp_allocator)
	for sqlite.step(query) == .Row {
		identifier: engine.Uuid
		copy(identifier[:], sqlite.column_blob(query, 1))
		append(
			&fields,
			Field {
				id = sqlite.column_integer(query, 0),
				uuid = identifier,
				resource_id = resource_id,
				name = strings.clone(sqlite.column_text(query, 2), context.temp_allocator),
				type = field_type_from_name(sqlite.column_text(query, 3)),
				required = sqlite.column_integer(query, 4) != 0,
			},
		)
	}
	return fields[:]
}

@(private)
field_named :: proc(fields: []Field, name: string) -> (field: Field, found: bool) {
	for candidate in fields {
		if candidate.name == name {
			return candidate, true
		}
	}
	return {}, false
}
