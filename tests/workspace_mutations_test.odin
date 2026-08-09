#+feature dynamic-literals
package tests

// Mutating a workspace: renames are metadata-only and never touch records;
// deletes drop metadata and storage together; record updates enforce the
// same field rules as creation; indexes are real; a field type change is a
// copy-rebuild that either converts every value or changes nothing.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../sqlite"
import "../workspace"

@(private = "file")
mutations_workspace :: proc(test: ^testing.T) -> (opened: ^workspace.Workspace, path: string) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-mutations-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	return created, path
}

@(private = "file")
finish_workspace :: proc(opened: ^workspace.Workspace, path: string) {
	workspace.close(opened)
	os.remove(path)
	delete(path)
}

@(private = "file")
single_record :: proc(
	test: ^testing.T,
	opened: ^workspace.Workspace,
	resource_uuid: engine.Uuid,
	name: string,
	value: engine.Value,
) -> engine.Uuid {
	values := make(map[string]engine.Value, context.temp_allocator)
	values[name] = value
	record_uuid, create_error := workspace.create_record(opened, resource_uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.None)
	return record_uuid
}

@(test)
workspace_renames_are_metadata_only :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	field, field_error := workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	testing.expect_value(test, field_error, workspace.Operation_Error.None)
	record_uuid := single_record(test, opened, resource.uuid, "name", "widget")

	testing.expect_value(test, workspace.rename_resource(opened, resource.uuid, "purchase"), workspace.Operation_Error.None)
	testing.expect_value(test, workspace.rename_field(opened, field.uuid, "title"), workspace.Operation_Error.None)

	renamed, renamed_found := workspace.resource_by_uuid(opened, resource.uuid)
	testing.expect(test, renamed_found, "renamed resource vanished")
	testing.expect_value(test, renamed.name, "purchase")

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, engine.equal_values(stored["title"], "widget"), "value lost across renames")
}

@(test)
workspace_rename_rejects_duplicates :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	_, _ = workspace.define_resource(opened, "order")
	second, _ := workspace.define_resource(opened, "customer")
	testing.expect_value(test, workspace.rename_resource(opened, second.uuid, "order"), workspace.Operation_Error.Duplicate_Resource)
}

@(test)
workspace_deletes_a_field_and_its_values :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	doomed, _ := workspace.define_field(opened, resource.uuid, "note", .Text, required = false)
	record_uuid := single_record(test, opened, resource.uuid, "name", "widget")

	testing.expect_value(test, workspace.delete_field(opened, doomed.uuid), workspace.Operation_Error.None)

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	_, still_there := stored["note"]
	testing.expect(test, !still_there, "deleted field still reads back")
}

@(test)
workspace_deletes_a_resource_entirely :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	single_record(test, opened, resource.uuid, "name", "widget")

	testing.expect_value(test, workspace.delete_resource(opened, resource.uuid), workspace.Operation_Error.None)

	_, found := workspace.resource_by_uuid(opened, resource.uuid)
	testing.expect(test, !found, "deleted resource still resolves")
	_, find_error := workspace.find_records(opened, resource.uuid)
	testing.expect_value(test, find_error, workspace.Operation_Error.Unknown_Resource)
}

@(test)
workspace_updates_a_record :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	workspace.define_field(opened, resource.uuid, "total", .Number, required = false)
	record_uuid := single_record(test, opened, resource.uuid, "name", "widget")

	changes := map[string]engine.Value {
		"total" = 99.5,
	}
	defer delete(changes)
	testing.expect_value(test, workspace.update_record(opened, resource.uuid, record_uuid, changes), workspace.Operation_Error.None)

	stored, _ := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect(test, engine.equal_values(stored["name"], "widget"), "untouched field changed")
	testing.expect(test, engine.equal_values(stored["total"], 99.5), "updated field did not change")

	missing := engine.generate_uuid()
	testing.expect_value(test, workspace.update_record(opened, resource.uuid, missing, changes), workspace.Operation_Error.Unknown_Record)

	required_to_null := map[string]engine.Value {
		"name" = nil,
	}
	defer delete(required_to_null)
	testing.expect_value(
		test,
		workspace.update_record(opened, resource.uuid, record_uuid, required_to_null),
		workspace.Operation_Error.Missing_Required,
	)
}

@(test)
workspace_deletes_and_counts_records :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)

	first := single_record(test, opened, resource.uuid, "name", "first")
	single_record(test, opened, resource.uuid, "name", "second")

	count, count_error := workspace.count_records(opened, resource.uuid)
	testing.expect_value(test, count_error, workspace.Operation_Error.None)
	testing.expect_value(test, count, i64(2))

	testing.expect_value(test, workspace.delete_record(opened, resource.uuid, first), workspace.Operation_Error.None)
	testing.expect_value(test, workspace.delete_record(opened, resource.uuid, first), workspace.Operation_Error.Unknown_Record)

	count, _ = workspace.count_records(opened, resource.uuid)
	testing.expect_value(test, count, i64(1))
}

@(test)
workspace_defines_and_deletes_real_indexes :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)

	index, index_error := workspace.define_index(opened, resource.uuid, "by_name", {"name"})
	testing.expect_value(test, index_error, workspace.Operation_Error.None)

	_, duplicate_error := workspace.define_index(opened, resource.uuid, "by_name", {"name"})
	testing.expect_value(test, duplicate_error, workspace.Operation_Error.Duplicate_Index)

	_, unknown_error := workspace.define_index(opened, resource.uuid, "by_mystery", {"mystery"})
	testing.expect_value(test, unknown_error, workspace.Operation_Error.Unknown_Field)

	// The index physically exists.
	statement, prepared := sqlite.prepare(
		opened.connection,
		"SELECT COUNT(*) FROM sqlite_master WHERE type = 'index' AND name = ?",
	)
	testing.expect(test, prepared, "sqlite_master query failed")
	internal_name := fmt.tprintf("i_%d", index.id)
	sqlite.bind_text(statement, 1, internal_name)
	testing.expect_value(test, sqlite.step(statement), sqlite.Step_Result.Row)
	testing.expect_value(test, sqlite.column_integer(statement, 0), i64(1))
	sqlite.finalize(statement)

	testing.expect_value(test, workspace.delete_index(opened, index.uuid), workspace.Operation_Error.None)

	confirm, confirm_prepared := sqlite.prepare(
		opened.connection,
		"SELECT COUNT(*) FROM sqlite_master WHERE type = 'index' AND name = ?",
	)
	testing.expect(test, confirm_prepared, "sqlite_master query failed")
	defer sqlite.finalize(confirm)
	sqlite.bind_text(confirm, 1, internal_name)
	testing.expect_value(test, sqlite.step(confirm), sqlite.Step_Result.Row)
	testing.expect_value(test, sqlite.column_integer(confirm, 0), i64(0))
}

@(test)
workspace_changes_a_field_type_by_rebuild :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	field, _ := workspace.define_field(opened, resource.uuid, "total", .Number, required = false)
	record_uuid := single_record(test, opened, resource.uuid, "total", 12.5)

	testing.expect_value(test, workspace.change_field_type(opened, field.uuid, .Text), workspace.Operation_Error.None)

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, engine.equal_values(stored["total"], "12.5"), "number did not convert to text")
}

@(test)
workspace_refuses_a_lossy_type_change :: proc(test: ^testing.T) {
	opened, path := mutations_workspace(test)
	defer finish_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	field, _ := workspace.define_field(opened, resource.uuid, "note", .Text, required = false)
	record_uuid := single_record(test, opened, resource.uuid, "note", "not a number")

	testing.expect_value(test, workspace.change_field_type(opened, field.uuid, .Number), workspace.Operation_Error.Conversion_Failed)

	// Nothing changed.
	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, engine.equal_values(stored["note"], "not a number"), "refused conversion still altered the value")
}
