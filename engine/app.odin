package engine

// App supplies every impure capability a program may touch. The engine
// validates a task's inputs before calling into the app and verifies
// the app's answer afterward. New impure tasks (http, db, ...) get a
// proc here rather than doing I/O themselves — which is also what makes them
// trivially mockable in tests.

import "core:log"
import "core:math/rand"

// One record-service check. rule is "exists" | "unique" | "references";
// parameters carries rule-specific extras (references: {"resource": ..,
// "field": ..}). The app answers per check, in order.
Service_Check :: struct {
	rule:       string,
	field:      string,
	value:      Value,
	parameters: map[string]Value,
}

// User-defined data, spoken entirely in resources, fields, records, and
// Values. The application answers with storage it owns (one workspace file
// per tenant); SQL never crosses this line in either direction. Every proc
// takes Data's own user pointer — the data store is its own capability, not
// necessarily the same state the other App procs share.
Data_Error :: enum {
	None,
	Duplicate_Resource,
	Unknown_Resource,
	Duplicate_Field,
	Unknown_Field,
	Missing_Required,
	Wrong_Type,
	Unknown_Record,
	Duplicate_Index,
	Unknown_Index,
	Unsupported_Conversion,
	Conversion_Failed,
	Storage_Failed,
}

Data_Resource :: struct {
	uuid: Uuid,
	name: string,
}

// type is the platform name: "text" | "toggle" | "number".
Data_Field :: struct {
	uuid:     Uuid,
	name:     string,
	type:     string,
	required: bool,
}

Data_Record :: struct {
	uuid:   Uuid,
	values: map[string]Value,
}

// comparison: "equal" | "not_equal" | "less" | "less_or_equal" | "greater"
// | "greater_or_equal".
Data_Condition :: struct {
	field:      string,
	comparison: string,
	value:      Value,
}

Data_Query :: struct {
	conditions: []Data_Condition,
	order_by:   string,
	descending: bool,
	limit:      int,
	offset:     int,
}

Data :: struct {
	user:              rawptr,
	resource_create:   proc(user: rawptr, name: string) -> (Data_Resource, Data_Error),
	resource_get:      proc(user: rawptr, resource: Uuid) -> (Data_Resource, []Data_Field, Data_Error),
	resource_find:     proc(user: rawptr) -> ([]Data_Resource, Data_Error),
	resource_rename:   proc(user: rawptr, resource: Uuid, name: string) -> Data_Error,
	resource_delete:   proc(user: rawptr, resource: Uuid) -> Data_Error,
	field_create:      proc(user: rawptr, resource: Uuid, name: string, type: string, required: bool) -> (Data_Field, Data_Error),
	field_rename:      proc(user: rawptr, field: Uuid, name: string) -> Data_Error,
	field_change_type: proc(user: rawptr, field: Uuid, type: string) -> Data_Error,
	field_delete:      proc(user: rawptr, field: Uuid) -> Data_Error,
	index_create:      proc(user: rawptr, resource: Uuid, name: string, fields: []string) -> (Uuid, Data_Error),
	index_delete:      proc(user: rawptr, index: Uuid) -> Data_Error,
	record_create:     proc(user: rawptr, resource: Uuid, values: map[string]Value) -> (Uuid, Data_Error),
	record_get:        proc(user: rawptr, resource: Uuid, record: Uuid) -> (map[string]Value, Data_Error),
	record_find:       proc(user: rawptr, resource: Uuid, query: Data_Query) -> ([]Data_Record, Data_Error),
	record_update:     proc(user: rawptr, resource: Uuid, record: Uuid, changes: map[string]Value) -> Data_Error,
	record_delete:     proc(user: rawptr, resource: Uuid, record: Uuid) -> Data_Error,
	record_count:      proc(user: rawptr, resource: Uuid) -> (i64, Data_Error),
	// The author-time performance linter: would running this query scan the
	// resource instead of using an index? Answered by the storage planner
	// itself, so it is exactly what execution would do.
	record_lint:       proc(user: rawptr, resource: Uuid, query: Data_Query) -> (scans: bool, error: Data_Error),
}

App :: struct {
	user:        rawptr,
	data:        Data,
	log:         proc(user: rawptr, level: Log_Level, message: string) -> bool,
	random:      proc(user: rawptr, min, max: f64) -> (f64, bool),
	// Transport only: perform the HTTP exchange and answer with the raw
	// response. The engine builds the request value, checks it, and shapes
	// the response; parsing bodies is the author's job (json_parse). Results
	// are allocated in context.temp_allocator. default_app leaves this nil —
	// Odin core has no TLS — so programs that reach the network need a
	// capable app (the CLI supplies one backed by curl).
	request:     proc(
		user: rawptr,
		method: string,
		url: string,
		headers: map[string]string,
		body: string,
	) -> (
		status: int,
		response_headers: map[string]string,
		response_body: string,
		ok: bool,
	),
	// Record-service validation, batched: every check in the slice targets
	// the one named resource and MUST be answered by one storage round
	// trip. passed[i] answers checks[i]. ok = false means the app lacks
	// the capability (fail closed).
	service:     proc(user: rawptr, resource: string, checks: []Service_Check) -> (passed: []bool, ok: bool),
	// Does the domain resolve in DNS? ok = false: capability missing.
	dns_resolve: proc(user: rawptr, domain: string) -> (resolved: bool, ok: bool),
	// Does an HTTP HEAD/GET of the URL answer at all? ok = false: capability missing.
	reachable:   proc(user: rawptr, url: string) -> (answered: bool, ok: bool),
}

default_app :: proc() -> App {
	return {
		log = proc(user: rawptr, level: Log_Level, message: string) -> bool {
			switch level {
			case .Debug:
				log.debug(message)
			case .Info:
				log.info(message)
			case .Warning:
				log.warn(message)
			case .Error:
				log.error(message)
			}
			return true
		},
		random = proc(user: rawptr, min, max: f64) -> (f64, bool) {
			return rand.float64_range(min, max), true
		},
	}
}
