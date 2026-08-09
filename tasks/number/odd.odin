package number

// odd — value: number task — outputs a toggle: is the number not evenly
// divisible by two? A composite: it compiles to
// logic.not(number.even(value)) — i.e. logic.none over a single
// number.multiple_of(value, 2) node — and does not exist at run time.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_number_odd := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "number.odd",
	description = "Whether the number is not evenly divisible by two.",
	input       = {{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_number_odd,
	compile     = compile_number_odd,
}

validate_number_odd :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_odd)
	return {type = {kind = .Toggle}}
}

compile_number_odd :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	divisor_literal := make(json.Object, allocator = context.temp_allocator)
	divisor_literal["type"] = json.String("value.number")
	divisor_literal["value"] = json.Float(2)
	merged := make(json.Object, allocator = context.temp_allocator)
	merged["value"] = object["value"]
	merged["divisor"] = divisor_literal
	multiple_of_node := compile_number_multiple_of(builder, merged)
	return schema.push(builder, .None, engine.node_operand(multiple_of_node))
}
