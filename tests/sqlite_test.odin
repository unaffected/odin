package tests

// The sqlite package: a thin binding over the system SQLite library. Open a
// file, execute statements, bind parameters, read rows, and get sentence-form
// errors back. Everything the workspace layer will build on.

import "core:fmt"
import "core:os"
import "core:testing"

import "../engine"
import "../sqlite"

// A unique path in the system temporary directory, removed when the test ends.
@(private = "file")
temporary_database_path :: proc(test: ^testing.T) -> string {
	identifier := engine.generate_uuid()
	directory, directory_error := os.temp_dir(context.temp_allocator)
	testing.expect(test, directory_error == nil, "no temporary directory available")
	return fmt.aprintf("%s/ruthless-test-%x.db", directory, ([16]u8)(identifier), allocator = context.allocator)
}

@(private = "file")
remove_database :: proc(path: string) {
	os.remove(path)
	delete(path)
}

@(test)
sqlite_open_creates_the_file :: proc(test: ^testing.T) {
	path := temporary_database_path(test)
	defer remove_database(path)

	connection, opened := sqlite.open(path)
	testing.expect(test, opened, "open failed")
	testing.expect(test, sqlite.close(connection), "close failed")
	testing.expect(test, os.exists(path), "database file was not created")
}

@(test)
sqlite_round_trips_every_column_kind :: proc(test: ^testing.T) {
	path := temporary_database_path(test)
	defer remove_database(path)

	connection, opened := sqlite.open(path)
	testing.expect(test, opened, "open failed")
	defer sqlite.close(connection)

	created := sqlite.execute(
		connection,
		"CREATE TABLE sample (id INTEGER PRIMARY KEY, uuid BLOB NOT NULL UNIQUE, name TEXT NOT NULL, amount REAL NOT NULL) STRICT",
	)
	testing.expect(test, created, "create table failed")

	identifier := engine.generate_uuid()

	statement, prepared := sqlite.prepare(connection, "INSERT INTO sample (uuid, name, amount) VALUES (?, ?, ?)")
	testing.expect(test, prepared, "prepare insert failed")
	sqlite.bind_blob(statement, 1, ([]u8)(identifier[:]))
	sqlite.bind_text(statement, 2, "widget")
	sqlite.bind_number(statement, 3, 12.5)
	testing.expect_value(test, sqlite.step(statement), sqlite.Step_Result.Done)
	sqlite.finalize(statement)

	query, query_prepared := sqlite.prepare(connection, "SELECT id, uuid, name, amount FROM sample WHERE uuid = ?")
	testing.expect(test, query_prepared, "prepare select failed")
	defer sqlite.finalize(query)
	sqlite.bind_blob(query, 1, ([]u8)(identifier[:]))
	testing.expect_value(test, sqlite.step(query), sqlite.Step_Result.Row)

	testing.expect_value(test, sqlite.column_integer(query, 0), i64(1))
	stored_identifier := sqlite.column_blob(query, 1)
	testing.expect(test, len(stored_identifier) == 16, "stored uuid is not 16 bytes")
	for byte_value, index in stored_identifier {
		testing.expect_value(test, byte_value, identifier[index])
	}
	testing.expect_value(test, sqlite.column_text(query, 2), "widget")
	testing.expect_value(test, sqlite.column_number(query, 3), 12.5)

	testing.expect_value(test, sqlite.step(query), sqlite.Step_Result.Done)
}

@(test)
sqlite_reports_errors_in_sentences :: proc(test: ^testing.T) {
	path := temporary_database_path(test)
	defer remove_database(path)

	connection, opened := sqlite.open(path)
	testing.expect(test, opened, "open failed")
	defer sqlite.close(connection)

	executed := sqlite.execute(connection, "NOT ACTUALLY SQL")
	testing.expect(test, !executed, "nonsense statement claimed success")
	message := sqlite.error_message(connection)
	testing.expect(test, len(message) > 0, "no error message for a failed statement")
}

@(test)
sqlite_rolls_back_a_transaction :: proc(test: ^testing.T) {
	path := temporary_database_path(test)
	defer remove_database(path)

	connection, opened := sqlite.open(path)
	testing.expect(test, opened, "open failed")
	defer sqlite.close(connection)

	testing.expect(test, sqlite.execute(connection, "CREATE TABLE sample (id INTEGER PRIMARY KEY, name TEXT NOT NULL) STRICT"), "create table failed")
	testing.expect(test, sqlite.execute(connection, "BEGIN"), "begin failed")
	testing.expect(test, sqlite.execute(connection, "INSERT INTO sample (name) VALUES ('doomed')"), "insert failed")
	testing.expect(test, sqlite.execute(connection, "ROLLBACK"), "rollback failed")

	statement, prepared := sqlite.prepare(connection, "SELECT COUNT(*) FROM sample")
	testing.expect(test, prepared, "prepare count failed")
	defer sqlite.finalize(statement)
	testing.expect_value(test, sqlite.step(statement), sqlite.Step_Result.Row)
	testing.expect_value(test, sqlite.column_integer(statement, 0), i64(0))
}
