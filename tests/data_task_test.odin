package tests

// The data tasks, end to end: authored JSON compiles, the program runs, and
// the App's data capability answers from a real workspace file. Identifiers
// cross the task boundary only as canonical uuid text — internal rowids
// never appear in any output value.

import "core:fmt"
import "core:os"
import "core:testing"

import "../compiler"
import "../engine"
import "../workspace"

@(private = "file")
data_workspace :: proc(test: ^testing.T) -> (application: engine.App, opened: ^workspace.Workspace, path: string) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-data-task-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)

	application = engine.default_app()
	application.data = workspace.data_bridge(created)
	return application, created, path
}

@(private = "file")
run_data_source :: proc(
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
	// The program owns the string table some result text points into; clone
	// before the deferred destroy frees it.
	return engine.clone_value(ran, context.temp_allocator), run_error
}

@(test)
data_tasks_create_define_and_read_back :: proc(test: ^testing.T) {
	application, opened, path := data_workspace(test)
	defer {
		workspace.close(opened)
		os.remove(path)
		delete(path)
	}

	// resource.create outputs {uuid, name}.
	created, create_error := run_data_source(
		test,
		`{"type": "resource.create", "name": {"type": "value.text", "value": "order"}}`,
		application,
	)
	testing.expect_value(test, create_error, engine.Run_Error.None)
	created_dictionary, is_dictionary := created.(map[string]engine.Value)
	if !testing.expect(test, is_dictionary, "resource.create must output a dictionary") {
		return
	}
	testing.expect(test, engine.equal_values(created_dictionary["name"], "order"), "name missing from output")
	resource_text, has_uuid := created_dictionary["uuid"].(string)
	if !testing.expect(test, has_uuid, "uuid missing from output") {
		return
	}
	_, uuid_parses := engine.parse_uuid(resource_text)
	testing.expect(test, uuid_parses, "resource uuid is not canonical text")

	// field.create attaches typed fields.
	field_source := fmt.tprintf(
		`{{"type": "flow.sequence", "steps": [
			{{"type": "field.create", "resource": {{"type": "value.text", "value": "%s"}}, "name": {{"type": "value.text", "value": "name"}}, "kind": "text", "required": true}},
			{{"type": "field.create", "resource": {{"type": "value.text", "value": "%s"}}, "name": {{"type": "value.text", "value": "total"}}, "kind": "number"}}
		]}}`,
		resource_text,
		resource_text,
	)
	field_result, field_error := run_data_source(test, field_source, application)
	testing.expect_value(test, field_error, engine.Run_Error.None)
	field_dictionary, field_is_dictionary := field_result.(map[string]engine.Value)
	if testing.expect(test, field_is_dictionary, "field.create must output a dictionary") {
		testing.expect(test, engine.equal_values(field_dictionary["kind"], "number"), "field kind missing")
		testing.expect(test, engine.equal_values(field_dictionary["required"], false), "field required flag missing")
	}

	// record.create outputs {uuid, values}; the stored values echo back.
	record_source := fmt.tprintf(
		`{{"type": "record.create", "resource": {{"type": "value.text", "value": "%s"}}, "values": {{"type": "value.dictionary", "entries": {{
			"name": {{"type": "value.text", "value": "widget"}},
			"total": {{"type": "value.number", "value": 12.5}}
		}}}}}}`,
		resource_text,
	)
	record_result, record_error := run_data_source(test, record_source, application)
	testing.expect_value(test, record_error, engine.Run_Error.None)
	record_dictionary, record_is_dictionary := record_result.(map[string]engine.Value)
	if !testing.expect(test, record_is_dictionary, "record.create must output a dictionary") {
		return
	}
	record_text, record_has_uuid := record_dictionary["uuid"].(string)
	if !testing.expect(test, record_has_uuid, "record uuid missing") {
		return
	}
	stored_values, values_present := record_dictionary["values"].(map[string]engine.Value)
	if testing.expect(test, values_present, "record values missing") {
		testing.expect(test, engine.equal_values(stored_values["name"], "widget"), "stored name wrong")
		testing.expect(test, engine.equal_values(stored_values["total"], 12.5), "stored total wrong")
	}

	// record.get reads one record by uuid.
	get_source := fmt.tprintf(
		`{{"type": "record.get", "resource": {{"type": "value.text", "value": "%s"}}, "record": {{"type": "value.text", "value": "%s"}}}}`,
		resource_text,
		record_text,
	)
	fetched, get_error := run_data_source(test, get_source, application)
	testing.expect_value(test, get_error, engine.Run_Error.None)
	fetched_dictionary, fetched_is_dictionary := fetched.(map[string]engine.Value)
	if testing.expect(test, fetched_is_dictionary, "record.get must output a dictionary") {
		testing.expect(test, engine.equal_values(fetched_dictionary["uuid"], record_text), "fetched uuid wrong")
		fetched_values := fetched_dictionary["values"].(map[string]engine.Value)
		testing.expect(test, engine.equal_values(fetched_values["total"], 12.5), "fetched total wrong")
	}

	// record.find filters with conditions; the internal id never appears.
	find_source := fmt.tprintf(
		`{{"type": "record.find", "resource": {{"type": "value.text", "value": "%s"}}, "conditions": {{"type": "value.list", "items": [
			{{"type": "value.dictionary", "entries": {{
				"field": {{"type": "value.text", "value": "total"}},
				"comparison": {{"type": "value.text", "value": "greater"}},
				"value": {{"type": "value.number", "value": 10}}
			}}}}
		]}}}}`,
		resource_text,
	)
	found, find_error := run_data_source(test, find_source, application)
	testing.expect_value(test, find_error, engine.Run_Error.None)
	found_list, found_is_list := found.([]engine.Value)
	if !testing.expect(test, found_is_list, "record.find must output a list") {
		return
	}
	testing.expect_value(test, len(found_list), 1)
	first := found_list[0].(map[string]engine.Value)
	testing.expect(test, engine.equal_values(first["uuid"], record_text), "found the wrong record")
	_, leaked := first["id"]
	testing.expect(test, !leaked, "internal id leaked into task output")
	first_values := first["values"].(map[string]engine.Value)
	_, values_leaked := first_values["id"]
	testing.expect(test, !values_leaked, "internal id leaked into record values")
}

@(test)
data_tasks_fail_cleanly :: proc(test: ^testing.T) {
	application, opened, path := data_workspace(test)
	defer {
		workspace.close(opened)
		os.remove(path)
		delete(path)
	}

	// A capability-free app fails closed.
	incapable := engine.default_app()
	_, missing_error := run_data_source(
		test,
		`{"type": "resource.create", "name": {"type": "value.text", "value": "order"}}`,
		incapable,
	)
	testing.expect_value(test, missing_error, engine.Run_Error.Missing_Capability)

	// A duplicate resource is a data failure, not a crash.
	_, first_error := run_data_source(
		test,
		`{"type": "resource.create", "name": {"type": "value.text", "value": "order"}}`,
		application,
	)
	testing.expect_value(test, first_error, engine.Run_Error.None)
	_, duplicate_error := run_data_source(
		test,
		`{"type": "resource.create", "name": {"type": "value.text", "value": "order"}}`,
		application,
	)
	testing.expect_value(test, duplicate_error, engine.Run_Error.Data_Failed)

	// A malformed uuid is a data failure before storage is ever asked.
	_, bad_uuid_error := run_data_source(
		test,
		`{"type": "record.get", "resource": {"type": "value.text", "value": "not-a-uuid"}, "record": {"type": "value.text", "value": "also-not"}}`,
		application,
	)
	testing.expect_value(test, bad_uuid_error, engine.Run_Error.Data_Failed)
}
