package workspace

// Queries over one resource's records. Conditions compile to SQL with bound
// parameters — user input is data, never SQL text. The same compiled SELECT
// feeds two callers: find_records runs it, lint_query asks SQLite's planner
// whether running it would scan the table, so an author hears "define an
// index" before the workspace ever grows large enough to hurt.

import "core:fmt"
import "core:strings"

import "../engine"
import "../sqlite"

Comparison :: enum {
	Equal,
	Not_Equal,
	Less,
	Less_Or_Equal,
	Greater,
	Greater_Or_Equal,
}

Condition :: struct {
	field:      string,
	comparison: Comparison,
	value:      engine.Value,
}

Query :: struct {
	conditions: []Condition,
	order_by:   string,
	descending: bool,
	limit:      int,
	offset:     int,
}

// The SELECT a query compiles to, plus the fields whose values bind into it,
// in parameter order. Allocated in context.temp_allocator.
@(private)
Compiled_Query :: struct {
	sql:         string,
	bind_fields: []Field,
	bind_values: []engine.Value,
}

@(private)
compile_query :: proc(
	resource: Resource,
	fields: []Field,
	query: Query,
) -> (
	compiled: Compiled_Query,
	error: Operation_Error,
) {
	sql := strings.builder_make(context.temp_allocator)
	fmt.sbprint(&sql, "SELECT uuid")
	for field in fields {
		fmt.sbprintf(&sql, ", c_%d", field.id)
	}
	fmt.sbprintf(&sql, " FROM t_%d", resource.id)

	bind_fields := make([dynamic]Field, context.temp_allocator)
	bind_values := make([dynamic]engine.Value, context.temp_allocator)
	for condition, position in query.conditions {
		field, found := field_named(fields, condition.field)
		if !found {
			return {}, .Unknown_Field
		}
		if condition.value == nil || !value_matches(field.type, condition.value) {
			return {}, .Wrong_Type
		}
		fmt.sbprint(&sql, position == 0 ? " WHERE " : " AND ")
		fmt.sbprintf(&sql, "c_%d %s ?", field.id, comparison_sql(condition.comparison))
		append(&bind_fields, field)
		append(&bind_values, condition.value)
	}

	if query.order_by != "" {
		field, found := field_named(fields, query.order_by)
		if !found {
			return {}, .Unknown_Field
		}
		fmt.sbprintf(&sql, " ORDER BY c_%d %s", field.id, query.descending ? "DESC" : "ASC")
	} else {
		fmt.sbprint(&sql, " ORDER BY id")
	}

	if query.limit > 0 {
		fmt.sbprintf(&sql, " LIMIT %d", query.limit)
	}
	if query.offset > 0 {
		if query.limit <= 0 {
			fmt.sbprint(&sql, " LIMIT -1")
		}
		fmt.sbprintf(&sql, " OFFSET %d", query.offset)
	}

	return Compiled_Query{sql = strings.to_string(sql), bind_fields = bind_fields[:], bind_values = bind_values[:]}, .None
}

// Whether running this query would scan the table instead of using an index.
// The answer comes from SQLite's own planner (EXPLAIN QUERY PLAN), so it is
// exactly what execution would do — not a guess.
lint_query :: proc(
	open_workspace: ^Workspace,
	resource_uuid: engine.Uuid,
	query: Query,
) -> (
	scans: bool,
	error: Operation_Error,
) {
	resource, found := resource_by_uuid(open_workspace, resource_uuid)
	if !found {
		return false, .Unknown_Resource
	}
	fields := fields_of(open_workspace, resource.id)

	compiled := compile_query(resource, fields, query) or_return

	plan, prepared := sqlite.prepare(
		open_workspace.connection,
		fmt.tprintf("EXPLAIN QUERY PLAN %s", compiled.sql),
	)
	if !prepared {
		return false, .Statement_Failed
	}
	defer sqlite.finalize(plan)
	bind_compiled(plan, compiled)

	for sqlite.step(plan) == .Row {
		detail := sqlite.column_text(plan, 3)
		if strings.has_prefix(detail, "SCAN") {
			return true, .None
		}
	}
	return false, .None
}

@(private)
bind_compiled :: proc(statement: ^sqlite.Statement, compiled: Compiled_Query) {
	for field, position in compiled.bind_fields {
		bind_value(statement, position + 1, field.type, compiled.bind_values[position])
	}
}

@(private)
comparison_sql :: proc(comparison: Comparison) -> string {
	switch comparison {
	case .Equal:
		return "="
	case .Not_Equal:
		return "!="
	case .Less:
		return "<"
	case .Less_Or_Equal:
		return "<="
	case .Greater:
		return ">"
	case .Greater_Or_Equal:
		return ">="
	}
	return "="
}
