#+feature dynamic-literals
package tests

// Querying records: conditions compile to SQL with bound parameters, results
// order and paginate, and the linter tells an author when a query would scan
// the table instead of using an index — before the query ever runs.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../workspace"

@(private = "file")
queries_workspace :: proc(test: ^testing.T) -> (opened: ^workspace.Workspace, path: string, resource: workspace.Resource) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path = fmt.aprintf("%s/ruthless-queries-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)

	resource, _ = workspace.define_resource(created, "order")
	workspace.define_field(created, resource.uuid, "name", .Text, required = true)
	workspace.define_field(created, resource.uuid, "total", .Number, required = false)

	names := [3]string{"first", "second", "third"}
	for name, index in names {
		values := make(map[string]engine.Value, context.temp_allocator)
		values["name"] = name
		values["total"] = f64(index + 1)
		_, record_error := workspace.create_record(created, resource.uuid, values)
		testing.expect_value(test, record_error, workspace.Operation_Error.None)
	}

	return created, path, resource
}

@(private = "file")
done_querying :: proc(opened: ^workspace.Workspace, path: string) {
	workspace.close(opened)
	os.remove(path)
	delete(path)
}

@(test)
workspace_queries_filter_records :: proc(test: ^testing.T) {
	opened, path, resource := queries_workspace(test)
	defer done_querying(opened, path)

	query := workspace.Query {
		conditions = {{field = "name", comparison = .Equal, value = "second"}},
	}
	records, find_error := workspace.find_records(opened, resource.uuid, query)
	testing.expect_value(test, find_error, workspace.Operation_Error.None)
	testing.expect_value(test, len(records), 1)
	testing.expect(test, engine.equal_values(records[0].values["name"], "second"), "filter matched the wrong record")
}

@(test)
workspace_queries_compare_order_and_paginate :: proc(test: ^testing.T) {
	opened, path, resource := queries_workspace(test)
	defer done_querying(opened, path)

	query := workspace.Query {
		conditions = {{field = "total", comparison = .Greater, value = 1.0}},
		order_by   = "total",
		descending = true,
		limit      = 1,
	}
	records, find_error := workspace.find_records(opened, resource.uuid, query)
	testing.expect_value(test, find_error, workspace.Operation_Error.None)
	testing.expect_value(test, len(records), 1)
	testing.expect(test, engine.equal_values(records[0].values["total"], 3.0), "wrong record on top")

	query.offset = 1
	records, find_error = workspace.find_records(opened, resource.uuid, query)
	testing.expect_value(test, find_error, workspace.Operation_Error.None)
	testing.expect_value(test, len(records), 1)
	testing.expect(test, engine.equal_values(records[0].values["total"], 2.0), "offset skipped the wrong record")
}

@(test)
workspace_queries_reject_unknown_and_wrong_typed_conditions :: proc(test: ^testing.T) {
	opened, path, resource := queries_workspace(test)
	defer done_querying(opened, path)

	unknown := workspace.Query {
		conditions = {{field = "mystery", comparison = .Equal, value = "?"}},
	}
	_, unknown_error := workspace.find_records(opened, resource.uuid, unknown)
	testing.expect_value(test, unknown_error, workspace.Operation_Error.Unknown_Field)

	wrong := workspace.Query {
		conditions = {{field = "total", comparison = .Equal, value = "not a number"}},
	}
	_, wrong_error := workspace.find_records(opened, resource.uuid, wrong)
	testing.expect_value(test, wrong_error, workspace.Operation_Error.Wrong_Type)

	misordered := workspace.Query {
		order_by = "mystery",
	}
	_, order_error := workspace.find_records(opened, resource.uuid, misordered)
	testing.expect_value(test, order_error, workspace.Operation_Error.Unknown_Field)
}

@(test)
workspace_lint_flags_table_scans_until_an_index_exists :: proc(test: ^testing.T) {
	opened, path, resource := queries_workspace(test)
	defer done_querying(opened, path)

	query := workspace.Query {
		conditions = {{field = "name", comparison = .Equal, value = "second"}},
	}

	scans, lint_error := workspace.lint_query(opened, resource.uuid, query)
	testing.expect_value(test, lint_error, workspace.Operation_Error.None)
	testing.expect(test, scans, "an unindexed filter must lint as a scan")

	_, index_error := workspace.define_index(opened, resource.uuid, "by_name", {"name"})
	testing.expect_value(test, index_error, workspace.Operation_Error.None)

	scans, lint_error = workspace.lint_query(opened, resource.uuid, query)
	testing.expect_value(test, lint_error, workspace.Operation_Error.None)
	testing.expect(test, !scans, "an indexed filter must not lint as a scan")
}
