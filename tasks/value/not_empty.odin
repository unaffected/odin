package value

// not_empty — value: any task — outputs a toggle: the opposite of
// value.empty(value). A composite: it compiles to
// logic.none([value.empty(value)]) and does not exist at run time. The
// value operand is emitted exactly once — via schema.field, feeding
// value.empty — and reused nowhere else, so there is no risk of
// re-authoring (and re-emitting) it a second time the way number.sign's
// doc comment warns against.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_not_empty := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "value.not_empty",
	description = "Whether the value is not null, empty text, an empty list, or an empty dictionary.",
	input       = {{name = "value", description = "The value to test.", shape = .Task, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_value_not_empty,
	compile     = compile_value_not_empty,
}

validate_value_not_empty :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_not_empty)
	return {type = {kind = .Toggle}}
}

compile_value_not_empty :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	empty := schema.push(builder, .Empty, engine.node_operand(value))
	return schema.push(builder, .None, engine.node_operand(empty))
}
