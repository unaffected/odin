package text

// credit_card — value: text task, brand?: choice["any","visa","mastercard","amex"]
// (default "any") — outputs a toggle: does the text have the brand's
// number shape AND pass the Luhn checksum? A composite: compile switches
// on the authored brand choice and emits logic.all(text.matches(v, brand
// pattern), text.checksum(v, "luhn")).

import "core:encoding/json"

import "../../schema"
import "../../engine"

CREDIT_CARD_VISA_PATTERN :: `^4[0-9]{12}([0-9]{3})?$`
CREDIT_CARD_MASTERCARD_PATTERN :: `^(5[1-5][0-9]{14}|2[2-7][0-9]{14})$`
CREDIT_CARD_AMEX_PATTERN :: `^3[47][0-9]{13}$`
CREDIT_CARD_ANY_PATTERN :: `^[0-9 -]{12,23}$`

schema_text_credit_card := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.credit_card",
	description = "Whether the text is a valid credit card number for the given brand (shape plus Luhn checksum).",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		{
			name = "brand",
			description = "Which card brand's number shape to require: \"any\", \"visa\", \"mastercard\", or \"amex\".",
			shape = .Choice,
			choices = {"any", "visa", "mastercard", "amex"},
			requirement = .Optional,
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_credit_card,
	compile     = compile_text_credit_card,
}

validate_text_credit_card :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_credit_card)
	return {type = {kind = .Toggle}}
}

@(private = "file")
credit_card_brand_pattern :: proc(object: json.Object) -> string {
	if _, present := object["brand"]; present {
		switch schema.text_of(object, "brand") {
		case "visa":
			return CREDIT_CARD_VISA_PATTERN
		case "mastercard":
			return CREDIT_CARD_MASTERCARD_PATTERN
		case "amex":
			return CREDIT_CARD_AMEX_PATTERN
		}
	}
	return CREDIT_CARD_ANY_PATTERN
}

compile_text_credit_card :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	pattern := credit_card_brand_pattern(object)
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, pattern)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index("luhn")))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}
