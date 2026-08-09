package validate

// record — fields: [toggle tasks], document order — collects across a
// whole record's fields without bailing: every field's validate.field (or
// any toggle task) runs, so a record with problems in several fields
// reports all of them in one pass, in document order. A composite: it
// compiles to logic.all over the field nodes and does not exist at run
// time.
//
// This only collects correctly because logic.all resolves every child
// unconditionally (see tasks/logic/all.odin) — a plain short-circuiting
// AND would stop resolving (and therefore stop appending findings from)
// every field after the first failure, which is exactly the bail
// validate.field wants but validate.record must not have.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_record := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "validate.record",
	description = "Runs every field's checks, collecting findings across all of them.",
	input       = {{name = "fields", description = "One validate.field (or any toggle task) per document field, in order.", shape = .Task_List, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_validate_record,
	compile     = compile_validate_record,
}

validate_validate_record :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_validate_record)
	// An empty record compiles to logic.all over nothing, which is
	// vacuously true — a validator that can never find a problem. That is
	// an authoring mistake, refused here exactly as validate.field refuses
	// an empty "checks" list.
	fields := checked[0]
	if fields.present && !fields.produced.poisoned && len(fields.elements) == 0 {
		schema.report_empty_fields(report, path, schema_validate_record.name)
	}
	return {type = {kind = .Toggle}}
}

compile_validate_record :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, .All, ..schema.list_field(builder, object, "fields"))
}
