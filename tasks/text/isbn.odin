package text

// isbn — value: text task, edition?: choice["10","13","any"] (default
// "any") — outputs a toggle: does the text pass the named edition's shape
// and checksum? "10" is 9 digits plus a mod-11 check character (digit or
// X); "13" is a 978/979-prefixed 13-digit EAN. "any" accepts either
// (logic.some over both). A composite: compile switches on the authored
// edition choice and emits only the branch(es) it calls for.

import "core:encoding/json"

import "../../schema"
import "../../engine"

ISBN_10_PATTERN :: `^[0-9]{9}[0-9Xx]$`
ISBN_13_PATTERN :: `^97[89][0-9]{10}$`

schema_text_isbn := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.isbn",
	description = "Whether the text is a valid ISBN of the given edition (default \"any\").",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		{
			name = "edition",
			description = "Which ISBN edition to accept: \"10\", \"13\", or \"any\".",
			shape = .Choice,
			choices = {"10", "13", "any"},
			requirement = .Optional,
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_isbn,
	compile     = compile_text_isbn,
}

validate_text_isbn :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_isbn)
	return {type = {kind = .Toggle}}
}

@(private = "file")
isbn_edition_choice :: proc(object: json.Object) -> string {
	if _, present := object["edition"]; present {
		return schema.text_of(object, "edition")
	}
	return "any"
}

@(private = "file")
push_isbn_10_check :: proc(builder: ^schema.Builder, value: u32) -> u32 {
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, ISBN_10_PATTERN)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index("mod11")))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}

@(private = "file")
push_isbn_13_check :: proc(builder: ^schema.Builder, value: u32) -> u32 {
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, ISBN_13_PATTERN)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index("ean13")))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}

compile_text_isbn :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	switch isbn_edition_choice(object) {
	case "10":
		return push_isbn_10_check(builder, value)
	case "13":
		return push_isbn_13_check(builder, value)
	case:
		ten := push_isbn_10_check(builder, value)
		thirteen := push_isbn_13_check(builder, value)
		return schema.push(builder, .Some, engine.node_operand(ten), engine.node_operand(thirteen))
	}
}
