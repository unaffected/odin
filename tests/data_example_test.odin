package tests

// The whole data catalog in one authored document:
// examples/data/inventory.json ensures its resource, fields, and index
// exist (create on the first run, skip after), upserts its records
// through find + conditional, and ends on a filtered, ordered
// record.find — proving task chaining (context.set / context.get /
// value.get / list.filter callbacks) works against a real workspace end
// to end, and re-running is safe.

import "core:fmt"
import "core:os"
import "core:testing"

import "../compiler"
import "../engine"
import "../workspace"

INVENTORY_SCHEMA := #load("../examples/data/inventory.json", string)

@(test)
inventory_example_runs_end_to_end :: proc(test: ^testing.T) {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	path := fmt.aprintf("%s/ruthless-inventory-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)
	defer {
		os.remove(path)
		delete(path)
	}

	opened, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	defer workspace.close(opened)

	application := engine.default_app()
	application.data = workspace.data_bridge(opened)

	compiled, report, compile_ok := compiler.compile(transmute([]byte)INVENTORY_SCHEMA)
	testing.expectf(test, compile_ok, "compile failed: %v", report.problems)
	compiler.destroy_report(&report)
	if !compile_ok {
		return
	}
	defer engine.destroy(&compiled)

	result, run_error := engine.run_program(&compiled, application)
	testing.expect_value(test, run_error, engine.Run_Error.None)

	found, is_list := result.([]engine.Value)
	if !testing.expect(test, is_list, "the document must end on a record list") {
		return
	}
	testing.expect_value(test, len(found), 1)
	record := found[0].(map[string]engine.Value)
	values := record["values"].(map[string]engine.Value)
	testing.expect(test, engine.equal_values(values["name"], "gadget"), "the filter matched the wrong record")
	testing.expect(test, engine.equal_values(values["quantity"], 12.0), "the stored quantity is wrong")

	_, leaked := record["id"]
	testing.expect(test, !leaked, "internal id leaked into the example's output")

	// The same program against the same workspace: the ensure steps skip,
	// the upserts restock, and the second run is the proof the example is
	// safe to run forever.
	again, again_error := engine.run_program(&compiled, application)
	testing.expect_value(test, again_error, engine.Run_Error.None)
	restocked, restocked_is_list := again.([]engine.Value)
	if !testing.expect(test, restocked_is_list, "the second run must also end on a record list") {
		return
	}
	testing.expect_value(test, len(restocked), 2)
	first_values := restocked[0].(map[string]engine.Value)["values"].(map[string]engine.Value)
	second_values := restocked[1].(map[string]engine.Value)["values"].(map[string]engine.Value)
	testing.expect(test, engine.equal_values(first_values["name"], "gadget"), "descending order must put the gadget first")
	testing.expect(test, engine.equal_values(first_values["quantity"], 24.0), "the gadget upsert did not restock")
	testing.expect(test, engine.equal_values(second_values["name"], "widget"), "the widget must cross the threshold on run two")
	testing.expect(test, engine.equal_values(second_values["quantity"], 10.0), "the widget upsert did not restock")
}
