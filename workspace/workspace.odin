package workspace

// One SQLite file per workspace, completely segregated from every other
// workspace. The file is self-describing: metadata tables map display names
// to stable internal names, and `PRAGMA user_version` records the format so
// an open refuses anything this build does not understand — the same posture
// the engine takes toward program binaries.

import "core:fmt"
import "core:os"

import "../sqlite"

// Bump when the metadata layout changes; a mismatch refuses to open.
WORKSPACE_VERSION :: 1

Workspace :: struct {
	connection: ^sqlite.Connection,
	path:       string,
}

Workspace_Error :: enum {
	None,
	Missing_File,
	Already_Exists,
	Open_Failed,
	Initialize_Failed,
	Version_Mismatch,
}

// The metadata tables. User tables are named t_<id>, so the workspace_ prefix
// can never collide with them. Display names live here and only here —
// renames are metadata edits, never DDL.
@(private)
METADATA_SCHEMA :: `
CREATE TABLE workspace_resource (
	id   INTEGER PRIMARY KEY,
	uuid BLOB    NOT NULL UNIQUE,
	name TEXT    NOT NULL UNIQUE
) STRICT;
CREATE TABLE workspace_field (
	id          INTEGER PRIMARY KEY,
	uuid        BLOB    NOT NULL UNIQUE,
	resource_id INTEGER NOT NULL REFERENCES workspace_resource (id) ON DELETE CASCADE,
	name        TEXT    NOT NULL,
	type        TEXT    NOT NULL,
	required    INTEGER NOT NULL DEFAULT 0,
	UNIQUE (resource_id, name)
) STRICT;
CREATE TABLE workspace_index (
	id          INTEGER PRIMARY KEY,
	uuid        BLOB    NOT NULL UNIQUE,
	resource_id INTEGER NOT NULL REFERENCES workspace_resource (id) ON DELETE CASCADE,
	name        TEXT    NOT NULL,
	definition  TEXT    NOT NULL,
	UNIQUE (resource_id, name)
) STRICT;
`

create :: proc(path: string, allocator := context.allocator) -> (created: ^Workspace, error: Workspace_Error) {
	if os.exists(path) {
		return nil, .Already_Exists
	}

	connection, opened := sqlite.open(path)
	if !opened {
		return nil, .Open_Failed
	}

	initialized :=
		sqlite.execute(connection, "PRAGMA journal_mode = WAL") &&
		sqlite.execute(connection, "PRAGMA foreign_keys = ON") &&
		sqlite.execute(connection, "BEGIN") &&
		sqlite.execute(connection, METADATA_SCHEMA) &&
		sqlite.execute(connection, fmt.tprintf("PRAGMA user_version = %d", WORKSPACE_VERSION)) &&
		sqlite.execute(connection, "COMMIT")
	if !initialized {
		sqlite.close(connection)
		os.remove(path)
		return nil, .Initialize_Failed
	}

	return wrap(connection, path, allocator), .None
}

open :: proc(path: string, allocator := context.allocator) -> (opened: ^Workspace, error: Workspace_Error) {
	if !os.exists(path) {
		return nil, .Missing_File
	}

	connection, connection_opened := sqlite.open(path)
	if !connection_opened {
		return nil, .Open_Failed
	}

	version, version_read := read_version(connection)
	if !version_read {
		sqlite.close(connection)
		return nil, .Open_Failed
	}
	if version != WORKSPACE_VERSION {
		sqlite.close(connection)
		return nil, .Version_Mismatch
	}

	if !sqlite.execute(connection, "PRAGMA foreign_keys = ON") {
		sqlite.close(connection)
		return nil, .Open_Failed
	}

	return wrap(connection, path, allocator), .None
}

close :: proc(workspace: ^Workspace) {
	if workspace == nil {
		return
	}
	sqlite.close(workspace.connection)
	delete(workspace.path)
	free(workspace)
}

@(private)
wrap :: proc(connection: ^sqlite.Connection, path: string, allocator := context.allocator) -> ^Workspace {
	workspace := new(Workspace, allocator)
	workspace.connection = connection
	workspace.path = fmt.aprintf("%s", path, allocator = allocator)
	return workspace
}

@(private)
read_version :: proc(connection: ^sqlite.Connection) -> (version: i64, ok: bool) {
	statement, prepared := sqlite.prepare(connection, "PRAGMA user_version")
	if !prepared {
		return 0, false
	}
	defer sqlite.finalize(statement)
	if sqlite.step(statement) != .Row {
		return 0, false
	}
	return sqlite.column_integer(statement, 0), true
}
