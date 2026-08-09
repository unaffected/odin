#+feature dynamic-literals
package tests

// The App data capability: the engine-side contract the resource/field/
// record tasks call, and the workspace bridge that implements it. Tasks
// speak resources, fields, records, and Values; SQL never crosses the App
// line. The bridge is exercised here exactly the way a task will call it.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../workspace"

@(private = "file")
bridged_app :: proc(test: ^testing.T) -> (application: engine.App, opened: ^workspace.Workspace, path: string) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-bridge-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)

	application = engine.default_app()
	application.data = workspace.data_bridge(created)
	return application, created, path
}

@(private = "file")
done_with_bridge :: proc(opened: ^workspace.Workspace, path: string) {
	workspace.close(opened)
	os.remove(path)
	delete(path)
}

@(test)
app_data_bridge_round_trips_the_whole_surface :: proc(test: ^testing.T) {
	application, opened, path := bridged_app(test)
	defer done_with_bridge(opened, path)
	data := application.data

	// Resources and fields.
	resource, resource_error := data.resource_create(data.user, "order")
	testing.expect_value(test, resource_error, engine.Data_Error.None)
	testing.expect_value(test, resource.name, "order")

	_, name_error := data.field_create(data.user, resource.uuid, "name", "text", true)
	testing.expect_value(test, name_error, engine.Data_Error.None)
	total_field, total_error := data.field_create(data.user, resource.uuid, "total", "number", false)
	testing.expect_value(test, total_error, engine.Data_Error.None)

	fetched, fields, get_resource_error := data.resource_get(data.user, resource.uuid)
	testing.expect_value(test, get_resource_error, engine.Data_Error.None)
	testing.expect_value(test, fetched.name, "order")
	testing.expect_value(test, len(fields), 2)
	testing.expect_value(test, fields[0].name, "name")
	testing.expect_value(test, fields[0].type, "text")
	testing.expect(test, fields[0].required, "required flag lost")

	listed, list_error := data.resource_find(data.user)
	testing.expect_value(test, list_error, engine.Data_Error.None)
	testing.expect_value(test, len(listed), 1)

	// Records.
	values := map[string]engine.Value {
		"name"  = "widget",
		"total" = 12.5,
	}
	defer delete(values)
	record_uuid, create_error := data.record_create(data.user, resource.uuid, values)
	testing.expect_value(test, create_error, engine.Data_Error.None)

	stored, get_error := data.record_get(data.user, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, engine.Data_Error.None)
	testing.expect(test, engine.equal_values(stored["name"], "widget"), "name did not round-trip")

	query := engine.Data_Query {
		conditions = {{field = "total", comparison = "greater", value = 10.0}},
	}
	found, find_error := data.record_find(data.user, resource.uuid, query)
	testing.expect_value(test, find_error, engine.Data_Error.None)
	testing.expect_value(test, len(found), 1)
	testing.expect_value(test, found[0].uuid, record_uuid)

	changes := map[string]engine.Value {
		"total" = 20.0,
	}
	defer delete(changes)
	testing.expect_value(test, data.record_update(data.user, resource.uuid, record_uuid, changes), engine.Data_Error.None)
	count, count_error := data.record_count(data.user, resource.uuid)
	testing.expect_value(test, count_error, engine.Data_Error.None)
	testing.expect_value(test, count, i64(1))

	// Indexes, renames, type change.
	index_uuid, index_error := data.index_create(data.user, resource.uuid, "by_total", {"total"})
	testing.expect_value(test, index_error, engine.Data_Error.None)
	testing.expect_value(test, data.index_delete(data.user, index_uuid), engine.Data_Error.None)

	testing.expect_value(test, data.resource_rename(data.user, resource.uuid, "purchase"), engine.Data_Error.None)
	testing.expect_value(test, data.field_rename(data.user, total_field.uuid, "amount"), engine.Data_Error.None)
	testing.expect_value(test, data.field_change_type(data.user, total_field.uuid, "text"), engine.Data_Error.None)

	after, _ := data.record_get(data.user, resource.uuid, record_uuid)
	testing.expect(test, engine.equal_values(after["amount"], "20.0"), "type change through the bridge failed")

	// Deletes.
	testing.expect_value(test, data.record_delete(data.user, resource.uuid, record_uuid), engine.Data_Error.None)
	testing.expect_value(test, data.field_delete(data.user, total_field.uuid), engine.Data_Error.None)
	testing.expect_value(test, data.resource_delete(data.user, resource.uuid), engine.Data_Error.None)
	_, _, gone_error := data.resource_get(data.user, resource.uuid)
	testing.expect_value(test, gone_error, engine.Data_Error.Unknown_Resource)
}

@(test)
app_data_bridge_lints_scans :: proc(test: ^testing.T) {
	application, opened, path := bridged_app(test)
	defer done_with_bridge(opened, path)
	data := application.data

	resource, _ := data.resource_create(data.user, "order")
	_, _ = data.field_create(data.user, resource.uuid, "name", "text", true)

	query := engine.Data_Query {
		conditions = {{field = "name", comparison = "equal", value = "widget"}},
	}
	scans, lint_error := data.record_lint(data.user, resource.uuid, query)
	testing.expect_value(test, lint_error, engine.Data_Error.None)
	testing.expect(test, scans, "an unindexed filter must lint as a scan")

	_, _ = data.index_create(data.user, resource.uuid, "by_name", {"name"})
	scans, lint_error = data.record_lint(data.user, resource.uuid, query)
	testing.expect_value(test, lint_error, engine.Data_Error.None)
	testing.expect(test, !scans, "an indexed filter must not lint as a scan")
}

@(test)
app_data_bridge_translates_errors :: proc(test: ^testing.T) {
	application, opened, path := bridged_app(test)
	defer done_with_bridge(opened, path)
	data := application.data

	resource, _ := data.resource_create(data.user, "order")
	_, duplicate_error := data.resource_create(data.user, "order")
	testing.expect_value(test, duplicate_error, engine.Data_Error.Duplicate_Resource)

	_, bad_type_error := data.field_create(data.user, resource.uuid, "name", "mystery", false)
	testing.expect_value(test, bad_type_error, engine.Data_Error.Wrong_Type)

	missing := engine.generate_uuid()
	_, unknown_error := data.record_get(data.user, resource.uuid, missing)
	testing.expect_value(test, unknown_error, engine.Data_Error.Unknown_Record)

	bad_query := engine.Data_Query {
		conditions = {{field = "name", comparison = "sideways", value = "x"}},
	}
	_, comparison_error := data.record_find(data.user, resource.uuid, bad_query)
	testing.expect_value(test, comparison_error, engine.Data_Error.Wrong_Type)
}
