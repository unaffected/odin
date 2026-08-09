#+feature dynamic-literals
package tests

// The rest of the data catalog: reading and listing definitions, renames
// (metadata-only), deletes, record updates and counts, and real indexes —
// every task end to end through compiled programs against a real workspace.

import "core:fmt"
import "core:os"
import "core:testing"

import "../compiler"
import "../engine"
import "../workspace"

@(private = "file")
catalog_workspace :: proc(
	test: ^testing.T,
) -> (
	application: engine.App,
	opened: ^workspace.Workspace,
	path: string,
	resource_text: string,
	name_field_text: string,
	record_text: string,
) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-catalog-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	create_error: workspace.Workspace_Error
	opened, create_error = workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)

	application = engine.default_app()
	application.data = workspace.data_bridge(opened)
	data := application.data

	resource, resource_error := data.resource_create(data.user, "order")
	testing.expect_value(test, resource_error, engine.Data_Error.None)
	name_field, name_error := data.field_create(data.user, resource.uuid, "name", "text", true)
	testing.expect_value(test, name_error, engine.Data_Error.None)
	_, total_error := data.field_create(data.user, resource.uuid, "total", "number", false)
	testing.expect_value(test, total_error, engine.Data_Error.None)

	values := map[string]engine.Value {
		"name"  = "widget",
		"total" = 12.5,
	}
	defer delete(values)
	record_uuid, record_error := data.record_create(data.user, resource.uuid, values)
	testing.expect_value(test, record_error, engine.Data_Error.None)

	resource_text = engine.format_uuid(resource.uuid, context.allocator)
	name_field_text = engine.format_uuid(name_field.uuid, context.allocator)
	record_text = engine.format_uuid(record_uuid, context.allocator)
	return
}

@(private = "file")
run_catalog_source :: proc(
	test: ^testing.T,
	source: string,
	application: engine.App,
	location := #caller_location,
) -> (
	result: engine.Value,
	error: engine.Run_Error,
) {
	compiled, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return nil, .Invalid_Node
	}
	defer engine.destroy(&compiled)
	ran, run_error := engine.run_program(&compiled, application)
	return engine.clone_value(ran, context.temp_allocator), run_error
}

@(private = "file")
text_task :: proc(value: string) -> string {
	return fmt.tprintf(`{{"type": "value.text", "value": "%s"}}`, value)
}

@(test)
data_catalog_reads_lists_and_renames :: proc(test: ^testing.T) {
	application, opened, path, resource_text, name_field_text, record_text := catalog_workspace(test)
	defer {
		delete(resource_text)
		delete(name_field_text)
		delete(record_text)
		workspace.close(opened)
		os.remove(path)
		delete(path)
	}

	// resource.get: identity plus every field definition.
	got, get_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "resource.get", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect_value(test, get_error, engine.Run_Error.None)
	resource_dictionary := got.(map[string]engine.Value)
	testing.expect(test, engine.equal_values(resource_dictionary["name"], "order"), "resource name wrong")
	field_list, fields_present := resource_dictionary["fields"].([]engine.Value)
	if testing.expect(test, fields_present, "resource.get must list fields") {
		testing.expect_value(test, len(field_list), 2)
		first_field := field_list[0].(map[string]engine.Value)
		testing.expect(test, engine.equal_values(first_field["name"], "name"), "field order wrong")
		testing.expect(test, engine.equal_values(first_field["required"], true), "required flag wrong")
	}

	// resource.find: every resource in the workspace.
	listed, list_error := run_catalog_source(test, `{"type": "resource.find"}`, application)
	testing.expect_value(test, list_error, engine.Run_Error.None)
	resource_list := listed.([]engine.Value)
	testing.expect_value(test, len(resource_list), 1)

	// resource.update: metadata-only rename.
	renamed, rename_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "resource.update", "resource": %s, "name": %s}}`, text_task(resource_text), text_task("purchase")),
		application,
	)
	testing.expect_value(test, rename_error, engine.Run_Error.None)
	renamed_dictionary := renamed.(map[string]engine.Value)
	testing.expect(test, engine.equal_values(renamed_dictionary["name"], "purchase"), "rename did not echo")

	// field.get and field.find.
	field_got, field_get_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "field.get", "resource": %s, "field": %s}}`, text_task(resource_text), text_task(name_field_text)),
		application,
	)
	testing.expect_value(test, field_get_error, engine.Run_Error.None)
	field_dictionary := field_got.(map[string]engine.Value)
	testing.expect(test, engine.equal_values(field_dictionary["kind"], "text"), "field kind wrong")

	fields_found, field_find_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "field.find", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect_value(test, field_find_error, engine.Run_Error.None)
	testing.expect_value(test, len(fields_found.([]engine.Value)), 2)

	// field.update: rename plus kind change; values convert.
	_, field_update_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "field.update", "field": %s, "name": %s}}`, text_task(name_field_text), text_task("title")),
		application,
	)
	testing.expect_value(test, field_update_error, engine.Run_Error.None)
	after_update, _ := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "field.get", "resource": %s, "field": %s}}`, text_task(resource_text), text_task(name_field_text)),
		application,
	)
	testing.expect(test, engine.equal_values(after_update.(map[string]engine.Value)["name"], "title"), "field rename lost")
}

@(test)
data_catalog_updates_counts_deletes_and_indexes :: proc(test: ^testing.T) {
	application, opened, path, resource_text, name_field_text, record_text := catalog_workspace(test)
	defer {
		delete(resource_text)
		delete(name_field_text)
		delete(record_text)
		workspace.close(opened)
		os.remove(path)
		delete(path)
	}

	// record.update echoes the stored record.
	updated, update_error := run_catalog_source(
		test,
		fmt.tprintf(
			`{{"type": "record.update", "resource": %s, "record": %s, "values": {{"type": "value.dictionary", "entries": {{"total": {{"type": "value.number", "value": 99.5}}}}}}}}`,
			text_task(resource_text),
			text_task(record_text),
		),
		application,
	)
	testing.expect_value(test, update_error, engine.Run_Error.None)
	updated_values := updated.(map[string]engine.Value)["values"].(map[string]engine.Value)
	testing.expect(test, engine.equal_values(updated_values["total"], 99.5), "update did not stick")
	testing.expect(test, engine.equal_values(updated_values["name"], "widget"), "untouched field changed")

	// record.count.
	count, count_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "record.count", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect_value(test, count_error, engine.Run_Error.None)
	testing.expect(test, engine.equal_values(count, 1.0), "count wrong")

	// index.create and index.delete.
	index_made, index_error := run_catalog_source(
		test,
		fmt.tprintf(
			`{{"type": "index.create", "resource": %s, "name": %s, "fields": {{"type": "value.list", "items": [%s]}}}}`,
			text_task(resource_text),
			text_task("by_name"),
			text_task("name"),
		),
		application,
	)
	testing.expect_value(test, index_error, engine.Run_Error.None)
	index_text, index_has_uuid := index_made.(map[string]engine.Value)["uuid"].(string)
	testing.expect(test, index_has_uuid, "index uuid missing")

	_, index_delete_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "index.delete", "index": %s}}`, text_task(index_text)),
		application,
	)
	testing.expect_value(test, index_delete_error, engine.Run_Error.None)

	// record.delete, then the count drops.
	_, record_delete_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "record.delete", "resource": %s, "record": %s}}`, text_task(resource_text), text_task(record_text)),
		application,
	)
	testing.expect_value(test, record_delete_error, engine.Run_Error.None)
	after_delete, _ := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "record.count", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect(test, engine.equal_values(after_delete, 0.0), "count did not drop")

	// field.delete, then resource.delete, then the resource is gone.
	_, field_delete_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "field.delete", "field": %s}}`, text_task(name_field_text)),
		application,
	)
	testing.expect_value(test, field_delete_error, engine.Run_Error.None)

	_, resource_delete_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "resource.delete", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect_value(test, resource_delete_error, engine.Run_Error.None)

	_, gone_error := run_catalog_source(
		test,
		fmt.tprintf(`{{"type": "resource.get", "resource": %s}}`, text_task(resource_text)),
		application,
	)
	testing.expect_value(test, gone_error, engine.Run_Error.Data_Failed)
}
