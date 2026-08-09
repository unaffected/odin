#+feature dynamic-literals
package tests

// The workspace operations layer: define resources and fields (real DDL over
// stable internal names), then create, fetch, and list records. This is the
// surface the resource/field/record components will adapt onto. Values read
// back are allocated in context.temp_allocator, following engine.Value.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../workspace"

@(private = "file")
operations_workspace :: proc(test: ^testing.T) -> (opened: ^workspace.Workspace, path: string) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-operations-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	return created, path
}

@(private = "file")
release_workspace :: proc(opened: ^workspace.Workspace, path: string) {
	workspace.close(opened)
	os.remove(path)
	delete(path)
}

@(test)
workspace_round_trips_a_record :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, resource_error := workspace.define_resource(opened, "order")
	testing.expect_value(test, resource_error, workspace.Operation_Error.None)

	_, name_error := workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	testing.expect_value(test, name_error, workspace.Operation_Error.None)
	_, paid_error := workspace.define_field(opened, resource.uuid, "paid", .Toggle, required = false)
	testing.expect_value(test, paid_error, workspace.Operation_Error.None)
	_, total_error := workspace.define_field(opened, resource.uuid, "total", .Number, required = false)
	testing.expect_value(test, total_error, workspace.Operation_Error.None)

	values := map[string]engine.Value {
		"name"  = "widget",
		"paid"  = true,
		"total" = 12.5,
	}
	defer delete(values)

	record_uuid, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.None)

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, engine.equal_values(stored["name"], "widget"), "name did not round-trip")
	testing.expect(test, engine.equal_values(stored["paid"], true), "paid did not round-trip")
	testing.expect(test, engine.equal_values(stored["total"], 12.5), "total did not round-trip")
}

@(test)
workspace_leaves_optional_fields_null :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "customer")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)
	workspace.define_field(opened, resource.uuid, "note", .Text, required = false)

	values := map[string]engine.Value {
		"name" = "cody",
	}
	defer delete(values)

	record_uuid, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.None)

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, stored["note"] == nil, "an omitted optional field must read back null")
}

@(test)
workspace_allows_a_field_named_id_without_leaking_the_rowid :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	// Display names map to stable internal columns (c_<n>), so a user field
	// named "id" is just a name — it can never collide with, or expose, the
	// internal rowid.
	resource, _ := workspace.define_resource(opened, "order")
	_, field_error := workspace.define_field(opened, resource.uuid, "id", .Number, required = false)
	testing.expect_value(test, field_error, workspace.Operation_Error.None)

	values := map[string]engine.Value {
		"id" = 777.0,
	}
	defer delete(values)
	record_uuid, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.None)

	stored, get_error := workspace.get_record(opened, resource.uuid, record_uuid)
	testing.expect_value(test, get_error, workspace.Operation_Error.None)
	testing.expect(test, engine.equal_values(stored["id"], 777.0), "the user's own id field must round-trip")
}

@(test)
workspace_rejects_duplicate_resource_names :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	_, first_error := workspace.define_resource(opened, "order")
	testing.expect_value(test, first_error, workspace.Operation_Error.None)
	_, second_error := workspace.define_resource(opened, "order")
	testing.expect_value(test, second_error, workspace.Operation_Error.Duplicate_Resource)
}

@(test)
workspace_rejects_unknown_resources_and_fields :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	missing := engine.generate_uuid()
	_, field_error := workspace.define_field(opened, missing, "name", .Text, required = false)
	testing.expect_value(test, field_error, workspace.Operation_Error.Unknown_Resource)

	resource, _ := workspace.define_resource(opened, "order")

	values := map[string]engine.Value {
		"mystery" = "value",
	}
	defer delete(values)
	_, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.Unknown_Field)
}

@(test)
workspace_requires_required_fields :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)

	values := map[string]engine.Value{}
	defer delete(values)
	_, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.Missing_Required)
}

@(test)
workspace_rejects_wrong_typed_values :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "total", .Number, required = false)

	values := map[string]engine.Value {
		"total" = "not a number",
	}
	defer delete(values)
	_, create_error := workspace.create_record(opened, resource.uuid, values)
	testing.expect_value(test, create_error, workspace.Operation_Error.Wrong_Type)
}

@(test)
workspace_gets_nothing_for_an_unknown_record :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	missing := engine.generate_uuid()
	_, get_error := workspace.get_record(opened, resource.uuid, missing)
	testing.expect_value(test, get_error, workspace.Operation_Error.Unknown_Record)
}

@(test)
workspace_finds_records_in_creation_order :: proc(test: ^testing.T) {
	opened, path := operations_workspace(test)
	defer release_workspace(opened, path)

	resource, _ := workspace.define_resource(opened, "order")
	workspace.define_field(opened, resource.uuid, "name", .Text, required = true)

	names := [3]string{"first", "second", "third"}
	for name in names {
		values := map[string]engine.Value {
			"name" = name,
		}
		_, create_error := workspace.create_record(opened, resource.uuid, values)
		testing.expect_value(test, create_error, workspace.Operation_Error.None)
		delete(values)
	}

	records, find_error := workspace.find_records(opened, resource.uuid)
	testing.expect_value(test, find_error, workspace.Operation_Error.None)
	testing.expect_value(test, len(records), 3)
	for record, index in records {
		testing.expect(test, engine.equal_values(record.values["name"], names[index]), "records out of creation order")
	}
}
