package text

// json — value: text task — outputs a toggle: does the text parse as
// JSON? Implemented as
// logic.not(guard.equal(codec.json_parse(v, fallback: SENTINEL), SENTINEL)):
// codec.json_parse only resolves its fallback operand when parsing fails,
// so comparing the parse result against that same sentinel answers
// exactly "did parsing fail". guard.equal does deep structural equality
// (engine.equal_values), which handles dictionaries, so this rides the
// existing kernel without a new primitive — see tasks/guard/equal.odin
// (its inputs are both `produces = {kind = .Any}`, no kind restriction).
//
// The sentinel is a one-entry dictionary, {"$ruthless.sentinel": true},
// emitted TWICE — once as json_parse's fallback, once as guard.equal's
// other operand — because an operand is a node ref into one particular
// place in the program; json_parse's fallback and guard.equal's right
// side are two different operand slots, not one value flowing to both
// (contrast number.sign, which legitimately reuses one node ref as two
// different operands of the SAME already-resolved subtree — the sentinel
// here isn't a shared subtree, it's two independently-authored literals
// that happen to compile to equal values, which is exactly what
// equal_values's deep comparison is for).
//
// Theoretical collision: an adversarial JSON document whose parsed value
// is exactly {"$ruthless.sentinel": true} is indistinguishable from a
// parse failure — this composite reports it invalid, a false negative.
// Accepted: the key is namespaced and a real document expressing that
// exact one-entry shape by accident is not a realistic concern.

import "core:encoding/json"

import "../../schema"
import "../../engine"

SENTINEL_KEY :: "$ruthless.sentinel"

schema_text_json := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.json",
	description = "Whether the text parses as JSON.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_json,
	compile     = compile_text_json,
}

validate_text_json :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_json)
	return {type = {kind = .Toggle}}
}

compile_text_json :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	fallback := push_sentinel_dictionary(builder)
	parsed := schema.push(builder, .Json_Parse, engine.node_operand(value), engine.node_operand(fallback))
	comparison_sentinel := push_sentinel_dictionary(builder)
	equal := schema.push(builder, .Equal, engine.node_operand(parsed), engine.node_operand(comparison_sentinel))
	return schema.push(builder, .None, engine.node_operand(equal))
}

@(private = "file")
push_sentinel_dictionary :: proc(builder: ^schema.Builder) -> u32 {
	key := schema.intern(builder, SENTINEL_KEY)
	marker := schema.push(builder, .Toggle, engine.immediate_operand(1))
	return schema.push(builder, .Dictionary, engine.text_operand(key), engine.node_operand(marker))
}
