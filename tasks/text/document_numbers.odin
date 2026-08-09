package text

// document_numbers — six national document-number validators, one file
// per Task 15b: cpf, cnpj (Brazilian), bsn (Dutch), pesel, nip (Polish),
// nif (Portuguese). Each is a composite over the same two kernels — a
// digit-shape text.matches and a text.checksum against the algorithm of
// the same name (checksum.odin) — exactly the credit_card/iban/isbn
// pattern (see tasks/text/credit_card.odin). The value operand is emitted
// exactly ONCE per composite, via schema.field, then referenced by node
// index from both the shape and the checksum node — see
// tasks/number/sign.odin's header comment for why re-authoring the value
// JSON a second time would silently duplicate it instead.

import "core:encoding/json"

import "../../schema"
import "../../engine"

CPF_PATTERN :: `^[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2}$`
CNPJ_PATTERN :: `^[0-9]{2}\.?[0-9]{3}\.?[0-9]{3}/?[0-9]{4}-?[0-9]{2}$`
BSN_PATTERN :: `^[0-9]{9}$`
PESEL_PATTERN :: `^[0-9]{11}$`
// The three hyphens are each independently optional, so this single
// pattern already accepts both the grouped form ("123-456-78-90") and 10
// bare digits ("1234567890") without needing an alternation.
NIP_PATTERN :: `^[0-9]{3}-?[0-9]{3}-?[0-9]{2}-?[0-9]{2}$`
NIF_PATTERN :: `^[0-9]{9}$`

@(private = "file")
push_document_number :: proc(builder: ^schema.Builder, object: json.Object, pattern: string, algorithm: string) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	shape := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, pattern)))
	checksum := schema.push(builder, .Checksum, engine.node_operand(value), engine.immediate_operand(checksum_choice_index(algorithm)))
	return schema.push(builder, .All, engine.node_operand(shape), engine.node_operand(checksum))
}

schema_text_cpf := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.cpf",
	description = "Whether the text is a valid Brazilian CPF number (shape plus its two mod-11 check digits).",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_cpf,
	compile     = compile_text_cpf,
}

validate_text_cpf :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_cpf)
	return {type = {kind = .Toggle}}
}

compile_text_cpf :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, CPF_PATTERN, "cpf")
}

schema_text_cnpj := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.cnpj",
	description = "Whether the text is a valid Brazilian CNPJ number (shape plus its two mod-11 check digits).",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_cnpj,
	compile     = compile_text_cnpj,
}

validate_text_cnpj :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_cnpj)
	return {type = {kind = .Toggle}}
}

compile_text_cnpj :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, CNPJ_PATTERN, "cnpj")
}

schema_text_bsn := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.bsn",
	description = "Whether the text is a valid Dutch BSN (citizen service number): 9 digits passing the mod-11 \"11-proof\" check.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_bsn,
	compile     = compile_text_bsn,
}

validate_text_bsn :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_bsn)
	return {type = {kind = .Toggle}}
}

compile_text_bsn :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, BSN_PATTERN, "bsn")
}

schema_text_pesel := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.pesel",
	description = "Whether the text is a valid Polish PESEL (national identification number): 11 digits passing its weighted check digit.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_pesel,
	compile     = compile_text_pesel,
}

validate_text_pesel :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_pesel)
	return {type = {kind = .Toggle}}
}

compile_text_pesel :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, PESEL_PATTERN, "pesel")
}

schema_text_nip := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.nip",
	description = "Whether the text is a valid Polish NIP (tax identification number): 10 digits (grouped or bare) passing its weighted check digit.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_nip,
	compile     = compile_text_nip,
}

validate_text_nip :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_nip)
	return {type = {kind = .Toggle}}
}

compile_text_nip :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, NIP_PATTERN, "nip")
}

schema_text_nif := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.nif",
	description = "Whether the text is a valid Portuguese NIF (tax identification number): 9 digits passing its mod-11 check digit.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_nif,
	compile     = compile_text_nif,
}

validate_text_nif :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_nif)
	return {type = {kind = .Toggle}}
}

compile_text_nif :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return push_document_number(builder, object, NIF_PATTERN, "nif")
}
