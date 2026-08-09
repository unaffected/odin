package tests

// The workspace package: one SQLite file per workspace. Creating a workspace
// initializes the metadata tables and stamps the format version; opening one
// checks that version and refuses anything unexpected — the same posture the
// engine takes toward program binaries.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../sqlite"
import "../workspace"

@(private = "file")
temporary_workspace_path :: proc(test: ^testing.T) -> string {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	return fmt.aprintf("%s/ruthless-workspace-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)
}

@(private = "file")
remove_workspace :: proc(path: string) {
	os.remove(path)
	delete(path)
}

@(test)
workspace_create_then_open_round_trips :: proc(test: ^testing.T) {
	path := temporary_workspace_path(test)
	defer remove_workspace(path)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	workspace.close(created)

	opened, open_error := workspace.open(path)
	testing.expect_value(test, open_error, workspace.Workspace_Error.None)
	defer workspace.close(opened)

	// The metadata tables exist and are empty.
	statement, prepared := sqlite.prepare(
		opened.connection,
		"SELECT (SELECT COUNT(*) FROM workspace_resource) + (SELECT COUNT(*) FROM workspace_field)",
	)
	testing.expect(test, prepared, "metadata tables are missing")
	defer sqlite.finalize(statement)
	testing.expect_value(test, sqlite.step(statement), sqlite.Step_Result.Row)
	testing.expect_value(test, sqlite.column_integer(statement, 0), i64(0))
}

@(test)
workspace_open_refuses_a_missing_file :: proc(test: ^testing.T) {
	path := temporary_workspace_path(test)
	defer delete(path)

	_, open_error := workspace.open(path)
	testing.expect_value(test, open_error, workspace.Workspace_Error.Missing_File)
}

@(test)
workspace_open_refuses_a_version_mismatch :: proc(test: ^testing.T) {
	path := temporary_workspace_path(test)
	defer remove_workspace(path)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	workspace.close(created)

	connection, opened := sqlite.open(path)
	testing.expect(test, opened, "raw open failed")
	testing.expect(test, sqlite.execute(connection, "PRAGMA user_version = 9999"), "version stamp failed")
	sqlite.close(connection)

	_, open_error := workspace.open(path)
	testing.expect_value(test, open_error, workspace.Workspace_Error.Version_Mismatch)
}

@(test)
workspace_create_refuses_an_existing_file :: proc(test: ^testing.T) {
	path := temporary_workspace_path(test)
	defer remove_workspace(path)

	created, create_error := workspace.create(path)
	testing.expect_value(test, create_error, workspace.Workspace_Error.None)
	workspace.close(created)

	_, second_error := workspace.create(path)
	testing.expect_value(test, second_error, workspace.Workspace_Error.Already_Exists)
}
