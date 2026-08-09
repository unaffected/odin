package number

// sign — value: number task — outputs text: "positive", "negative", or
// "zero". A composite: it compiles to
// flow.conditional(guard.greater(value, 0), value.text("positive"),
// flow.conditional(guard.less(value, 0), value.text("negative"),
// value.text("zero"))) and does not exist at run time.
//
// The value operand is emitted exactly ONCE — via schema.field, before
// either comparison is built — and its resulting node index is reused as
// the node-ref operand of both guard.greater and guard.less. This format
// permits it: an operand is a node ref, and any earlier node may be
// referenced by any number of later nodes (see engine/spec.odin's operand
// tagging). Re-authoring the "value" JSON fragment a second time (the way
// number.odd's divisor literal is built fresh) would instead re-compile
// the value subtree and emit it twice — silently duplicating whatever
// side effects it carries. Do not do that here.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_number_sign := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "number.sign",
	description = "Whether the number is positive, negative, or zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Task, produces = {kind = .Number}}},
	output      = {kind = .Text},
	validate    = validate_number_sign,
	compile     = compile_number_sign,
}

validate_number_sign :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_number_sign)
	return {type = {kind = .Text}}
}

compile_number_sign :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once

	zero := schema.push(builder, .Number, schema.number_operand(builder, 0))

	is_positive := schema.push(builder, .Greater, engine.node_operand(value), engine.node_operand(zero))
	positive_text := schema.push(builder, .Text, engine.text_operand(schema.intern(builder, "positive")))

	is_negative := schema.push(builder, .Less, engine.node_operand(value), engine.node_operand(zero))
	negative_text := schema.push(builder, .Text, engine.text_operand(schema.intern(builder, "negative")))
	zero_text := schema.push(builder, .Text, engine.text_operand(schema.intern(builder, "zero")))

	when_not_positive := schema.push(builder, .Conditional, engine.node_operand(is_negative), engine.node_operand(negative_text), engine.node_operand(zero_text))
	return schema.push(builder, .Conditional, engine.node_operand(is_positive), engine.node_operand(positive_text), engine.node_operand(when_not_positive))
}
