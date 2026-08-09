package workspace

// Mutations over an existing workspace. The rules the whole platform leans
// on: a rename touches metadata and never DDL; a delete removes metadata and
// storage in one transaction; a type change is a copy-rebuild that either
// converts every value or leaves the workspace exactly as it was.

import "core:fmt"
import "core:strconv"
import "core:strings"

import "../engine"
import "../sqlite"

Index :: struct {
	id:          i64,
	uuid:        engine.Uuid,
	resource_id: i64,
	name:        string,
	definition:  string,
}

rename_resource :: proc(open_workspace: ^Workspace, resource_uuid: engine.Uuid, new_name: string) -> Operation_Error {
	connection := open_workspace.connection

	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return .Unknown_Resource
	}
	if resource.name != new_name && resource_name_taken(connection, new_name) {
		return .Duplicate_Resource
	}

	update, prepared := sqlite.prepare(connection, "UPDATE workspace_resource SET name = ? WHERE id = ?")
	if !prepared {
		return .Statement_Failed
	}
	defer sqlite.finalize(update)
	sqlite.bind_text(update, 1, new_name)
	sqlite.bind_integer(update, 2, resource.id)
	return sqlite.step(update) == .Done ? .None : .Statement_Failed
}

rename_field :: proc(open_workspace: ^Workspace, field_uuid: engine.Uuid, new_name: string) -> Operation_Error {
	connection := open_workspace.connection

	field, found := field_by_uuid(open_workspace, field_uuid)
	if !found {
		return .Unknown_Field
	}
	if field.name != new_name && field_name_taken(connection, field.resource_id, new_name) {
		return .Duplicate_Field
	}

	update, prepared := sqlite.prepare(connection, "UPDATE workspace_field SET name = ? WHERE id = ?")
	if !prepared {
		return .Statement_Failed
	}
	defer sqlite.finalize(update)
	sqlite.bind_text(update, 1, new_name)
	sqlite.bind_integer(update, 2, field.id)
	return sqlite.step(update) == .Done ? .None : .Statement_Failed
}

delete_resource :: proc(open_workspace: ^Workspace, resource_uuid: engine.Uuid) -> Operation_Error {
	connection := open_workspace.connection

	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return .Unknown_Resource
	}

	removed :=
		sqlite.execute(connection, "BEGIN") &&
		remove_metadata_row(connection, "workspace_resource", resource.id) &&
		sqlite.execute(connection, fmt.tprintf("DROP TABLE t_%d", resource.id)) &&
		sqlite.execute(connection, "COMMIT")
	if !removed {
		sqlite.execute(connection, "ROLLBACK")
		return .Statement_Failed
	}
	return .None
}

delete_field :: proc(open_workspace: ^Workspace, field_uuid: engine.Uuid) -> Operation_Error {
	connection := open_workspace.connection

	field, found := field_by_uuid(open_workspace, field_uuid)
	if !found {
		return .Unknown_Field
	}

	if !sqlite.execute(connection, "BEGIN") {
		return .Statement_Failed
	}

	// Indexes over the doomed column go first — SQLite refuses to drop an
	// indexed column.
	column_token := fmt.tprintf("c_%d", field.id)
	for dependent in indexes_of(open_workspace, field.resource_id) {
		if !index_references_column(dependent.definition, column_token) {
			continue
		}
		dropped :=
			remove_metadata_row(connection, "workspace_index", dependent.id) &&
			sqlite.execute(connection, fmt.tprintf("DROP INDEX i_%d", dependent.id))
		if !dropped {
			sqlite.execute(connection, "ROLLBACK")
			return .Statement_Failed
		}
	}

	removed :=
		remove_metadata_row(connection, "workspace_field", field.id) &&
		sqlite.execute(connection, fmt.tprintf("ALTER TABLE t_%d DROP COLUMN c_%d", field.resource_id, field.id)) &&
		sqlite.execute(connection, "COMMIT")
	if !removed {
		sqlite.execute(connection, "ROLLBACK")
		return .Statement_Failed
	}
	return .None
}

update_record :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	record_uuid: engine.Uuid,
	changes: map[string]engine.Value,
) -> Operation_Error {
	connection := open_workspace.connection

	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return .Unknown_Resource
	}
	if len(changes) == 0 {
		return .None
	}
	fields := fields_of(open_workspace, resource.id)

	changed_fields := make([dynamic]Field, context.temp_allocator)
	for name, value in changes {
		field, field_found := field_named(fields, name)
		if !field_found {
			return .Unknown_Field
		}
		if value == nil {
			if field.required {
				return .Missing_Required
			}
		} else if !value_matches(field.type, value) {
			return .Wrong_Type
		}
		append(&changed_fields, field)
	}

	sql := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sql, "UPDATE t_%d SET ", resource.id)
	for field, index in changed_fields {
		if index > 0 {
			fmt.sbprint(&sql, ", ")
		}
		fmt.sbprintf(&sql, "c_%d = ?", field.id)
	}
	fmt.sbprint(&sql, " WHERE uuid = ?")

	update, prepared := sqlite.prepare(connection, strings.to_string(sql))
	if !prepared {
		return .Statement_Failed
	}
	defer sqlite.finalize(update)

	for field, index in changed_fields {
		bind_value(update, index + 1, field.type, changes[field.name])
	}
	identifier := record_uuid
	sqlite.bind_blob(update, len(changed_fields) + 1, ([]u8)(identifier[:]))

	if sqlite.step(update) != .Done {
		return .Statement_Failed
	}
	return sqlite.changed_rows(connection) > 0 ? .None : .Unknown_Record
}

delete_record :: proc(open_workspace: ^Workspace, resource_uuid: engine.Uuid, record_uuid: engine.Uuid) -> Operation_Error {
	connection := open_workspace.connection

	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return .Unknown_Resource
	}

	remove, prepared := sqlite.prepare(connection, fmt.tprintf("DELETE FROM t_%d WHERE uuid = ?", resource.id))
	if !prepared {
		return .Statement_Failed
	}
	defer sqlite.finalize(remove)
	identifier := record_uuid
	sqlite.bind_blob(remove, 1, ([]u8)(identifier[:]))

	if sqlite.step(remove) != .Done {
		return .Statement_Failed
	}
	return sqlite.changed_rows(connection) > 0 ? .None : .Unknown_Record
}

count_records :: proc(open_workspace: ^Workspace, resource_uuid: engine.Uuid) -> (count: i64, error: Operation_Error) {
	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return 0, .Unknown_Resource
	}

	query, prepared := sqlite.prepare(open_workspace.connection, fmt.tprintf("SELECT COUNT(*) FROM t_%d", resource.id))
	if !prepared {
		return 0, .Statement_Failed
	}
	defer sqlite.finalize(query)
	if sqlite.step(query) != .Row {
		return 0, .Statement_Failed
	}
	return sqlite.column_integer(query, 0), .None
}

define_index :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	name: string,
	field_names: []string,
) -> (
	index: Index,
	error: Operation_Error,
) {
	connection := open_workspace.connection

	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return {}, .Unknown_Resource
	}
	if index_name_taken(connection, resource.id, name) {
		return {}, .Duplicate_Index
	}

	fields := fields_of(open_workspace, resource.id)
	definition := strings.builder_make(context.temp_allocator)
	for field_name, position in field_names {
		field, field_found := field_named(fields, field_name)
		if !field_found {
			return {}, .Unknown_Field
		}
		if position > 0 {
			fmt.sbprint(&definition, ", ")
		}
		fmt.sbprintf(&definition, "c_%d", field.id)
	}
	definition_text := strings.to_string(definition)

	identifier := engine.generate_uuid()

	if !sqlite.execute(connection, "BEGIN") {
		return {}, .Statement_Failed
	}

	insert, insert_prepared := sqlite.prepare(
		connection,
		"INSERT INTO workspace_index (uuid, resource_id, name, definition) VALUES (?, ?, ?, ?)",
	)
	if !insert_prepared {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}
	sqlite.bind_blob(insert, 1, ([]u8)(identifier[:]))
	sqlite.bind_integer(insert, 2, resource.id)
	sqlite.bind_text(insert, 3, name)
	sqlite.bind_text(insert, 4, definition_text)
	inserted := sqlite.step(insert) == .Done
	sqlite.finalize(insert)

	index_id := sqlite.last_inserted_row(connection)
	created :=
		inserted &&
		sqlite.execute(connection, fmt.tprintf("CREATE INDEX i_%d ON t_%d (%s)", index_id, resource.id, definition_text)) &&
		sqlite.execute(connection, "COMMIT")
	if !created {
		sqlite.execute(connection, "ROLLBACK")
		return {}, .Statement_Failed
	}

	return Index {
			id = index_id,
			uuid = identifier,
			resource_id = resource.id,
			name = strings.clone(name, context.temp_allocator),
			definition = strings.clone(definition_text, context.temp_allocator),
		},
		.None
}

delete_index :: proc(open_workspace: ^Workspace, index_uuid: engine.Uuid) -> Operation_Error {
	connection := open_workspace.connection

	index, found := index_by_uuid(open_workspace, index_uuid)
	if !found {
		return .Unknown_Index
	}

	removed :=
		sqlite.execute(connection, "BEGIN") &&
		remove_metadata_row(connection, "workspace_index", index.id) &&
		sqlite.execute(connection, fmt.tprintf("DROP INDEX i_%d", index.id)) &&
		sqlite.execute(connection, "COMMIT")
	if !removed {
		sqlite.execute(connection, "ROLLBACK")
		return .Statement_Failed
	}
	return .None
}

// A type change rebuilds the table: a mirror table with the new column type,
// every row copied through a conversion, then the mirror takes the original's
// name and the resource's indexes are recreated. If any value refuses to
// convert, nothing changes at all.
change_field_type :: proc(open_workspace: ^Workspace, field_uuid: engine.Uuid, new_type: Field_Type) -> Operation_Error {
	connection := open_workspace.connection

	field, found := field_by_uuid(open_workspace, field_uuid)
	if !found {
		return .Unknown_Field
	}
	if field.type == new_type {
		return .None
	}

	conversion, supported := conversion_expression(field, new_type)
	if !supported {
		return .Unsupported_Conversion
	}

	if field.type == .Text && new_type == .Number && !every_text_value_is_a_number(open_workspace, field) {
		return .Conversion_Failed
	}

	fields := fields_of(open_workspace, field.resource_id)

	mirror := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&mirror, "CREATE TABLE t_%d_rebuild (id INTEGER PRIMARY KEY, uuid BLOB NOT NULL UNIQUE", field.resource_id)
	for sibling in fields {
		type := sibling.id == field.id ? new_type : sibling.type
		fmt.sbprintf(&mirror, ", c_%d %s", sibling.id, column_type(type))
	}
	fmt.sbprint(&mirror, ") STRICT")

	copy_rows := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&copy_rows, "INSERT INTO t_%d_rebuild SELECT id, uuid", field.resource_id)
	for sibling in fields {
		if sibling.id == field.id {
			fmt.sbprintf(&copy_rows, ", %s", conversion)
		} else {
			fmt.sbprintf(&copy_rows, ", c_%d", sibling.id)
		}
	}
	fmt.sbprintf(&copy_rows, " FROM t_%d", field.resource_id)

	rebuilt :=
		sqlite.execute(connection, "BEGIN") &&
		sqlite.execute(connection, strings.to_string(mirror)) &&
		sqlite.execute(connection, strings.to_string(copy_rows)) &&
		sqlite.execute(connection, fmt.tprintf("DROP TABLE t_%d", field.resource_id)) &&
		sqlite.execute(connection, fmt.tprintf("ALTER TABLE t_%d_rebuild RENAME TO t_%d", field.resource_id, field.resource_id)) &&
		update_field_type(connection, field.id, new_type)

	if rebuilt {
		for dependent in indexes_of(open_workspace, field.resource_id) {
			rebuilt =
				rebuilt &&
				sqlite.execute(
					connection,
					fmt.tprintf("CREATE INDEX i_%d ON t_%d (%s)", dependent.id, field.resource_id, dependent.definition),
				)
		}
	}

	if !(rebuilt && sqlite.execute(connection, "COMMIT")) {
		sqlite.execute(connection, "ROLLBACK")
		return .Statement_Failed
	}
	return .None
}

// Every index of a resource in definition order, allocated in
// context.temp_allocator.
indexes_of :: proc(open_workspace: ^Workspace, resource_id: i64) -> []Index {
	query, prepared := sqlite.prepare(
		open_workspace.connection,
		"SELECT id, uuid, name, definition FROM workspace_index WHERE resource_id = ? ORDER BY id",
	)
	if !prepared {
		return nil
	}
	defer sqlite.finalize(query)
	sqlite.bind_integer(query, 1, resource_id)

	indexes := make([dynamic]Index, context.temp_allocator)
	for sqlite.step(query) == .Row {
		identifier: engine.Uuid
		copy(identifier[:], sqlite.column_blob(query, 1))
		append(
			&indexes,
			Index {
				id = sqlite.column_integer(query, 0),
				uuid = identifier,
				resource_id = resource_id,
				name = strings.clone(sqlite.column_text(query, 2), context.temp_allocator),
				definition = strings.clone(sqlite.column_text(query, 3), context.temp_allocator),
			},
		)
	}
	return indexes[:]
}

field_by_uuid :: proc(open_workspace: ^Workspace, field_uuid: engine.Uuid) -> (field: Field, found: bool) {
	identifier := field_uuid
	query, prepared := sqlite.prepare(
		open_workspace.connection,
		"SELECT id, resource_id, name, type, required FROM workspace_field WHERE uuid = ?",
	)
	if !prepared {
		return {}, false
	}
	defer sqlite.finalize(query)
	sqlite.bind_blob(query, 1, ([]u8)(identifier[:]))
	if sqlite.step(query) != .Row {
		return {}, false
	}
	return Field {
			id = sqlite.column_integer(query, 0),
			uuid = field_uuid,
			resource_id = sqlite.column_integer(query, 1),
			name = strings.clone(sqlite.column_text(query, 2), context.temp_allocator),
			type = field_type_from_name(sqlite.column_text(query, 3)),
			required = sqlite.column_integer(query, 4) != 0,
		},
		true
}

@(private = "file")
index_by_uuid :: proc(open_workspace: ^Workspace, index_uuid: engine.Uuid) -> (index: Index, found: bool) {
	identifier := index_uuid
	query, prepared := sqlite.prepare(
		open_workspace.connection,
		"SELECT id, resource_id, name, definition FROM workspace_index WHERE uuid = ?",
	)
	if !prepared {
		return {}, false
	}
	defer sqlite.finalize(query)
	sqlite.bind_blob(query, 1, ([]u8)(identifier[:]))
	if sqlite.step(query) != .Row {
		return {}, false
	}
	return Index {
			id = sqlite.column_integer(query, 0),
			uuid = index_uuid,
			resource_id = sqlite.column_integer(query, 1),
			name = strings.clone(sqlite.column_text(query, 2), context.temp_allocator),
			definition = strings.clone(sqlite.column_text(query, 3), context.temp_allocator),
		},
		true
}

@(private = "file")
index_name_taken :: proc(connection: ^sqlite.Connection, resource_id: i64, name: string) -> bool {
	query, prepared := sqlite.prepare(connection, "SELECT id FROM workspace_index WHERE resource_id = ? AND name = ?")
	if !prepared {
		return false
	}
	defer sqlite.finalize(query)
	sqlite.bind_integer(query, 1, resource_id)
	sqlite.bind_text(query, 2, name)
	return sqlite.step(query) == .Row
}

@(private = "file")
index_references_column :: proc(definition: string, column_token: string) -> bool {
	for piece in strings.split(definition, ", ", context.temp_allocator) {
		if piece == column_token {
			return true
		}
	}
	return false
}

@(private = "file")
remove_metadata_row :: proc(connection: ^sqlite.Connection, table: string, row_id: i64) -> bool {
	remove, prepared := sqlite.prepare(connection, fmt.tprintf("DELETE FROM %s WHERE id = ?", table))
	if !prepared {
		return false
	}
	defer sqlite.finalize(remove)
	sqlite.bind_integer(remove, 1, row_id)
	return sqlite.step(remove) == .Done
}

@(private = "file")
update_field_type :: proc(connection: ^sqlite.Connection, field_id: i64, new_type: Field_Type) -> bool {
	update, prepared := sqlite.prepare(connection, "UPDATE workspace_field SET type = ? WHERE id = ?")
	if !prepared {
		return false
	}
	defer sqlite.finalize(update)
	sqlite.bind_text(update, 1, field_type_name(new_type))
	sqlite.bind_integer(update, 2, field_id)
	return sqlite.step(update) == .Done
}

@(private = "file")
conversion_expression :: proc(field: Field, new_type: Field_Type) -> (expression: string, supported: bool) {
	column := fmt.tprintf("c_%d", field.id)
	switch {
	case field.type == .Number && new_type == .Text:
		return fmt.tprintf("CAST(%s AS TEXT)", column), true
	case field.type == .Text && new_type == .Number:
		return fmt.tprintf("CAST(%s AS REAL)", column), true
	case field.type == .Toggle && new_type == .Text:
		return fmt.tprintf("CASE WHEN %s IS NULL THEN NULL WHEN %s THEN 'true' ELSE 'false' END", column, column), true
	}
	return "", false
}

@(private = "file")
every_text_value_is_a_number :: proc(open_workspace: ^Workspace, field: Field) -> bool {
	query, prepared := sqlite.prepare(
		open_workspace.connection,
		fmt.tprintf("SELECT c_%d FROM t_%d WHERE c_%d IS NOT NULL", field.id, field.resource_id, field.id),
	)
	if !prepared {
		return false
	}
	defer sqlite.finalize(query)
	for sqlite.step(query) == .Row {
		_, parsed := strconv.parse_f64(sqlite.column_text(query, 0))
		if !parsed {
			return false
		}
	}
	return true
}
