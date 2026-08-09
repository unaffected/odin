package number

// leap_year — value: number task (a year) — outputs a toggle: the
// Gregorian leap-year rule, (year % 4 == 0 AND year % 100 != 0) OR
// year % 400 == 0. A composite: it compiles to
// logic.some([logic.all([number.multiple_of(year, 4),
// logic.not(number.multiple_of(year, 100))]), number.multiple_of(year,
// 400)]) and does not exist at run time.
//
// The value (year) operand is emitted exactly ONCE — via schema.field —
// and its node index is reused as the node-ref operand of all three
// number.multiple_of nodes. See number.sign's header for why this is safe
// (any earlier node may be referenced by any number of later operands)
// and why re-authoring the JSON fragment instead would be wrong (it would
// re-emit, and so re-run, the value subtree three times).

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_number_leap_year := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "number.leap_year",
	description = "Whether the year is a Gregorian leap year.",
	input       = {{name = "value", description = "The year to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_number_leap_year,
	compile     = compile_number_leap_year,
}

validate_number_leap_year :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_leap_year)
	return {type = {kind = .Toggle}}
}

compile_number_leap_year :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	year := schema.field(builder, object, "value") // emitted once, referenced three times

	four := schema.push(builder, .Number, schema.number_operand(builder, 4))
	hundred := schema.push(builder, .Number, schema.number_operand(builder, 100))
	four_hundred := schema.push(builder, .Number, schema.number_operand(builder, 400))

	multiple_of_4 := schema.push(builder, .Multiple_Of, engine.node_operand(year), engine.node_operand(four))
	multiple_of_100 := schema.push(builder, .Multiple_Of, engine.node_operand(year), engine.node_operand(hundred))
	multiple_of_400 := schema.push(builder, .Multiple_Of, engine.node_operand(year), engine.node_operand(four_hundred))

	not_multiple_of_100 := schema.push(builder, .None, engine.node_operand(multiple_of_100))
	ordinary_leap_year := schema.push(builder, .All, engine.node_operand(multiple_of_4), engine.node_operand(not_multiple_of_100))
	return schema.push(builder, .Some, engine.node_operand(ordinary_leap_year), engine.node_operand(multiple_of_400))
}
