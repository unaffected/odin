package text

// country_code — value: text task — outputs a toggle: is the text one of
// the 249 ISO 3166-1 alpha-2 country codes (AD..ZW, including AX and
// XK-less current assignees as of this table's capture)? A composite:
// value.in_set(v, value.list(...)) with the full code list emitted as
// value.text elements — 249 two-operand elements is well inside a node's
// u16 operand-count limit.

import "core:encoding/json"

import "../../schema"
import "../../engine"

// ISO 3166-1 alpha-2, sorted, captured 2026-08 (source: pycountry's
// bundled ISO 3166-1 database). 249 codes.
ISO_3166_1_ALPHA_2 := []string {
	"AD", "AE", "AF", "AG", "AI", "AL", "AM", "AO", "AQ", "AR", "AS", "AT",
	"AU", "AW", "AX", "AZ", "BA", "BB", "BD", "BE", "BF", "BG", "BH", "BI",
	"BJ", "BL", "BM", "BN", "BO", "BQ", "BR", "BS", "BT", "BV", "BW", "BY",
	"BZ", "CA", "CC", "CD", "CF", "CG", "CH", "CI", "CK", "CL", "CM", "CN",
	"CO", "CR", "CU", "CV", "CW", "CX", "CY", "CZ", "DE", "DJ", "DK", "DM",
	"DO", "DZ", "EC", "EE", "EG", "EH", "ER", "ES", "ET", "FI", "FJ", "FK",
	"FM", "FO", "FR", "GA", "GB", "GD", "GE", "GF", "GG", "GH", "GI", "GL",
	"GM", "GN", "GP", "GQ", "GR", "GS", "GT", "GU", "GW", "GY", "HK", "HM",
	"HN", "HR", "HT", "HU", "ID", "IE", "IL", "IM", "IN", "IO", "IQ", "IR",
	"IS", "IT", "JE", "JM", "JO", "JP", "KE", "KG", "KH", "KI", "KM", "KN",
	"KP", "KR", "KW", "KY", "KZ", "LA", "LB", "LC", "LI", "LK", "LR", "LS",
	"LT", "LU", "LV", "LY", "MA", "MC", "MD", "ME", "MF", "MG", "MH", "MK",
	"ML", "MM", "MN", "MO", "MP", "MQ", "MR", "MS", "MT", "MU", "MV", "MW",
	"MX", "MY", "MZ", "NA", "NC", "NE", "NF", "NG", "NI", "NL", "NO", "NP",
	"NR", "NU", "NZ", "OM", "PA", "PE", "PF", "PG", "PH", "PK", "PL", "PM",
	"PN", "PR", "PS", "PT", "PW", "PY", "QA", "RE", "RO", "RS", "RU", "RW",
	"SA", "SB", "SC", "SD", "SE", "SG", "SH", "SI", "SJ", "SK", "SL", "SM",
	"SN", "SO", "SR", "SS", "ST", "SV", "SX", "SY", "SZ", "TC", "TD", "TF",
	"TG", "TH", "TJ", "TK", "TL", "TM", "TN", "TO", "TR", "TT", "TV", "TW",
	"TZ", "UA", "UG", "UM", "US", "UY", "UZ", "VA", "VC", "VE", "VG", "VI",
	"VN", "VU", "WF", "WS", "YE", "YT", "ZA", "ZM", "ZW",
}

schema_text_country_code := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.country_code",
	description = "Whether the text is a valid ISO 3166-1 alpha-2 country code.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_country_code,
	compile     = compile_text_country_code,
}

validate_text_country_code :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_country_code)
	return {type = {kind = .Toggle}}
}

compile_text_country_code :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	set := push_text_code_list(builder, ISO_3166_1_ALPHA_2)
	return schema.push(builder, .In_Set, engine.node_operand(value), engine.node_operand(set))
}

// Emits one value.text literal node per code and wraps them in a
// value.list node — the run-time shape value.in_set's "set" operand
// expects. Shared by country_code/currency_code/language_code.
push_text_code_list :: proc(builder: ^schema.Builder, codes: []string) -> u32 {
	items := make([]u32, len(codes), context.temp_allocator)
	for code, position in codes {
		element := schema.push(builder, .Text, engine.text_operand(schema.intern(builder, code)))
		items[position] = engine.node_operand(element)
	}
	return schema.push(builder, .List, ..items)
}
