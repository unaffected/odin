package validate

// field — checks: [toggle tasks], document order — groups one document
// field's rules with bail-per-field semantics: the first failing check
// suppresses the rest, so a field with several broken invariants reports
// exactly one finding (the first cause), not a flood of downstream noise
// from a value that was already known bad. A composite: it compiles to a
// right-nested chain of flow.conditional, each stopping on the first
// false check, and does not exist at run time.
//
// compile([c1, c2, c3]) =>
//   flow.conditional(condition: c1,
//     on_pass: flow.conditional(condition: c2, on_pass: c3, on_fail: value.toggle(false)),
//     on_fail: value.toggle(false))
//
// A single check compiles to just that check — no conditional wrapper, no
// extra value.toggle(false) node.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_field := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "validate.field",
	description = "Runs a field's rules in order, stopping at the first failure.",
	input       = {{name = "checks", description = "The rules for one field, in document order.", shape = .Task_List, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_validate_field,
	compile     = compile_validate_field,
}

validate_validate_field :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_validate_field)
	checks := checked[0]
	if checks.present && !checks.produced.poisoned && len(checks.elements) == 0 {
		schema.report_empty_checks(report, path, schema_validate_field.name)
	}
	return {type = {kind = .Toggle}}
}

compile_validate_field :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	checks := schema.list_field(builder, object, "checks")
	if len(checks) == 1 {
		return checks[0]
	}

	false_node := schema.push(builder, .Toggle, engine.immediate_operand(0))

	result := checks[len(checks) - 1]
	for position := len(checks) - 2; position >= 0; position -= 1 {
		result = schema.push(builder, .Conditional, engine.node_operand(checks[position]), engine.node_operand(result), engine.node_operand(false_node))
	}
	return result
}
