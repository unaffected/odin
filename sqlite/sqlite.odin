package sqlite

// A thin binding over the system SQLite library — open, execute, prepare,
// bind, step, read. The workspace layer builds on exactly this surface, and
// SQL never travels above it.
//
// Text and blob column values point into SQLite's own memory and are valid
// only until the statement steps again or finalizes; callers keep a copy.

import "core:c"
import "core:strings"

foreign import sqlite3 "system:sqlite3"

Connection :: struct {}
Statement :: struct {}

Step_Result :: enum {
	Row,
	Done,
	Error,
}

@(private)
RESULT_OK: c.int : 0
@(private)
RESULT_ROW: c.int : 100
@(private)
RESULT_DONE: c.int : 101

// SQLITE_TRANSIENT: SQLite copies the bound bytes before the call returns.
@(private)
transient := rawptr(~uintptr(0))

@(default_calling_convention = "c")
foreign sqlite3 {
	sqlite3_open :: proc(path: cstring, connection: ^^Connection) -> c.int ---
	sqlite3_close_v2 :: proc(connection: ^Connection) -> c.int ---
	sqlite3_exec :: proc(connection: ^Connection, sql: cstring, callback: rawptr, argument: rawptr, error_out: ^cstring) -> c.int ---
	sqlite3_errmsg :: proc(connection: ^Connection) -> cstring ---
	sqlite3_prepare_v2 :: proc(connection: ^Connection, sql: cstring, length: c.int, statement: ^^Statement, tail: ^cstring) -> c.int ---
	sqlite3_step :: proc(statement: ^Statement) -> c.int ---
	sqlite3_finalize :: proc(statement: ^Statement) -> c.int ---
	sqlite3_bind_int64 :: proc(statement: ^Statement, index: c.int, value: i64) -> c.int ---
	sqlite3_bind_double :: proc(statement: ^Statement, index: c.int, value: f64) -> c.int ---
	sqlite3_bind_text :: proc(statement: ^Statement, index: c.int, value: cstring, length: c.int, destructor: rawptr) -> c.int ---
	sqlite3_bind_blob :: proc(statement: ^Statement, index: c.int, value: rawptr, length: c.int, destructor: rawptr) -> c.int ---
	sqlite3_bind_null :: proc(statement: ^Statement, index: c.int) -> c.int ---
	sqlite3_column_int64 :: proc(statement: ^Statement, index: c.int) -> i64 ---
	sqlite3_column_double :: proc(statement: ^Statement, index: c.int) -> f64 ---
	sqlite3_column_text :: proc(statement: ^Statement, index: c.int) -> cstring ---
	sqlite3_column_blob :: proc(statement: ^Statement, index: c.int) -> rawptr ---
	sqlite3_column_bytes :: proc(statement: ^Statement, index: c.int) -> c.int ---
	sqlite3_column_count :: proc(statement: ^Statement) -> c.int ---
	sqlite3_column_type :: proc(statement: ^Statement, index: c.int) -> c.int ---
	sqlite3_last_insert_rowid :: proc(connection: ^Connection) -> i64 ---
	sqlite3_changes :: proc(connection: ^Connection) -> c.int ---
}

open :: proc(path: string) -> (connection: ^Connection, ok: bool) {
	path_text := strings.clone_to_cstring(path, context.temp_allocator)
	ok = sqlite3_open(path_text, &connection) == RESULT_OK
	return connection, ok
}

close :: proc(connection: ^Connection) -> bool {
	return sqlite3_close_v2(connection) == RESULT_OK
}

// Run a statement that produces no rows (schema changes, transactions,
// pragmas). For anything with results, prepare and step.
execute :: proc(connection: ^Connection, sql: string) -> bool {
	sql_text := strings.clone_to_cstring(sql, context.temp_allocator)
	return sqlite3_exec(connection, sql_text, nil, nil, nil) == RESULT_OK
}

error_message :: proc(connection: ^Connection) -> string {
	return string(sqlite3_errmsg(connection))
}

prepare :: proc(connection: ^Connection, sql: string) -> (statement: ^Statement, ok: bool) {
	sql_text := strings.clone_to_cstring(sql, context.temp_allocator)
	ok = sqlite3_prepare_v2(connection, sql_text, -1, &statement, nil) == RESULT_OK
	return statement, ok
}

step :: proc(statement: ^Statement) -> Step_Result {
	switch sqlite3_step(statement) {
	case RESULT_ROW:
		return .Row
	case RESULT_DONE:
		return .Done
	}
	return .Error
}

finalize :: proc(statement: ^Statement) -> bool {
	return sqlite3_finalize(statement) == RESULT_OK
}

// Parameter indexes are 1-based, as in SQLite itself.

bind_integer :: proc(statement: ^Statement, index: int, value: i64) -> bool {
	return sqlite3_bind_int64(statement, c.int(index), value) == RESULT_OK
}

bind_number :: proc(statement: ^Statement, index: int, value: f64) -> bool {
	return sqlite3_bind_double(statement, c.int(index), value) == RESULT_OK
}

bind_text :: proc(statement: ^Statement, index: int, value: string) -> bool {
	return sqlite3_bind_text(statement, c.int(index), cstring(raw_data(value)), c.int(len(value)), transient) == RESULT_OK
}

bind_blob :: proc(statement: ^Statement, index: int, value: []u8) -> bool {
	return sqlite3_bind_blob(statement, c.int(index), raw_data(value), c.int(len(value)), transient) == RESULT_OK
}

bind_null :: proc(statement: ^Statement, index: int) -> bool {
	return sqlite3_bind_null(statement, c.int(index)) == RESULT_OK
}

// Column indexes are 0-based, as in SQLite itself.

column_integer :: proc(statement: ^Statement, index: int) -> i64 {
	return sqlite3_column_int64(statement, c.int(index))
}

column_number :: proc(statement: ^Statement, index: int) -> f64 {
	return sqlite3_column_double(statement, c.int(index))
}

column_text :: proc(statement: ^Statement, index: int) -> string {
	return string(sqlite3_column_text(statement, c.int(index)))
}

column_blob :: proc(statement: ^Statement, index: int) -> []u8 {
	length := sqlite3_column_bytes(statement, c.int(index))
	if length <= 0 {
		return nil
	}
	return ([^]u8)(sqlite3_column_blob(statement, c.int(index)))[:length]
}

column_count :: proc(statement: ^Statement) -> int {
	return int(sqlite3_column_count(statement))
}

column_is_null :: proc(statement: ^Statement, index: int) -> bool {
	SQLITE_NULL: c.int : 5
	return sqlite3_column_type(statement, c.int(index)) == SQLITE_NULL
}

// The rowid the last INSERT on this connection produced.
last_inserted_row :: proc(connection: ^Connection) -> i64 {
	return sqlite3_last_insert_rowid(connection)
}

// How many rows the most recent INSERT, UPDATE, or DELETE touched.
changed_rows :: proc(connection: ^Connection) -> int {
	return int(sqlite3_changes(connection))
}
