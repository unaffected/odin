package text

// parse_date — value: text task, fallback?: any task — parses ISO-8601
// date-only text (YYYY-MM-DD) or RFC-3339 text
// (YYYY-MM-DDThh:mm:ss[Z|±hh:mm]) into a dictionary describing the
// moment. Date-only text is normalized by appending "T00:00:00Z" before
// handing it to core:time's rfc3339 parser. Unparseable text resolves the
// fallback, or fails the run with .Parse_Failed without one — the same
// operand shape and typecheck helper as codec.json_parse (node.a = value,
// node.b = fallback).
//
// Unlike json_parse, whose output is Any (it hands back whatever the JSON
// document contained), parse_date's success shape is fixed: nine named
// properties, eight numbers and one toggle. So its declared output type is
// the structural Dictionary those nine properties describe, not Any — and
// verify holds every run-time result (fallback included) to at least kind
// Dictionary. An author who supplies a non-dictionary fallback is trading
// away that guarantee, and verify catches it as .Invalid_Output.

import "core:encoding/json"
import "core:strings"
import "core:time"

import "../../schema"
import "../../engine"

// Property names, kept as static constants — value.dictionary's structural
// Type carries these strings by reference (see engine/type.odin), so a
// temp-allocated or otherwise transient string here would leave types[]
// dangling once the compile pass's temp allocator is reset.
PROPERTY_YEAR :: "year"
PROPERTY_MONTH :: "month"
PROPERTY_DAY :: "day"
PROPERTY_HOUR :: "hour"
PROPERTY_MINUTE :: "minute"
PROPERTY_SECOND :: "second"
PROPERTY_WEEKDAY :: "weekday"
PROPERTY_TIMESTAMP :: "timestamp"
PROPERTY_LEAP_YEAR :: "leap_year"

// The fixed output shape, in sorted name order (mirroring how
// value.dictionary's typecheck and value.verify's spec walk both order
// dictionary properties).
PARSE_DATE_TYPE := engine.Type {
	kind = .Dictionary,
	properties = []engine.Property{
		{name = PROPERTY_DAY, type = {kind = .Number}},
		{name = PROPERTY_HOUR, type = {kind = .Number}},
		{name = PROPERTY_LEAP_YEAR, type = {kind = .Toggle}},
		{name = PROPERTY_MINUTE, type = {kind = .Number}},
		{name = PROPERTY_MONTH, type = {kind = .Number}},
		{name = PROPERTY_SECOND, type = {kind = .Number}},
		{name = PROPERTY_TIMESTAMP, type = {kind = .Number}},
		{name = PROPERTY_WEEKDAY, type = {kind = .Number}},
		{name = PROPERTY_YEAR, type = {kind = .Number}},
	},
}

schema_text_parse_date := schema.Schema {
	id          = .Parse_Date,
	name        = "text.parse_date",
	description = "Parses ISO-8601/RFC-3339 date text into a dictionary describing the moment.",
	input       = {
		{name = "value", description = "The date or date-time text to parse.", shape = .Task, produces = {kind = .Text}},
		{name = "fallback", description = "Resolved when the text is not a valid date.", shape = .Task, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Dictionary},
	validate    = validate_text_parse_date,
	compile     = compile_text_parse_date,
	typecheck   = typecheck_text_parse_date,
	resolve     = resolve_text_parse_date,
	verify      = verify_text_parse_date,
	pure        = true,
}

validate_text_parse_date :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_parse_date)
	return {type = PARSE_DATE_TYPE}
}

compile_text_parse_date :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	if fallback, present := schema.optional_field(builder, object, "fallback"); present {
		return schema.push(builder, schema_text_parse_date.id, engine.node_operand(value), engine.node_operand(fallback))
	}
	return schema.push(builder, schema_text_parse_date.id, engine.node_operand(value))
}

typecheck_text_parse_date :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand_with_optional(program, node, index, types) or_return
	types[index] = PARSE_DATE_TYPE
	return .None
}

resolve_text_parse_date :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	text := engine.resolve_string_operand(running_engine, operands[0]) or_return

	normalized := text
	if is_date_only(text) {
		normalized = strings.concatenate({text, "T00:00:00Z"}, context.temp_allocator)
	}

	moment, consumed := time.rfc3339_to_time_utc(normalized)
	if consumed == 0 || consumed != len(normalized) {
		if len(operands) < 2 {
			return nil, .Parse_Failed
		}
		return engine.resolve_operand(running_engine, operands[1])
	}

	year, month, day := time.date(moment)
	hour, minute, second := time.clock(moment)
	weekday := time.weekday(moment)
	timestamp := time.time_to_unix(moment)

	entries := make(map[string]engine.Value, allocator = context.temp_allocator)
	entries[PROPERTY_YEAR] = f64(year)
	entries[PROPERTY_MONTH] = f64(int(month))
	entries[PROPERTY_DAY] = f64(day)
	entries[PROPERTY_HOUR] = f64(hour)
	entries[PROPERTY_MINUTE] = f64(minute)
	entries[PROPERTY_SECOND] = f64(second)
	entries[PROPERTY_WEEKDAY] = f64(int(weekday))
	entries[PROPERTY_TIMESTAMP] = f64(timestamp)
	entries[PROPERTY_LEAP_YEAR] = is_leap_year(year)
	return entries, .None
}

verify_text_parse_date :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Dictionary)
}

// Whether text is shaped exactly like a bare ISO-8601 date, YYYY-MM-DD,
// with no time component — the case core:time's rfc3339 parser does not
// accept directly and this task normalizes by appending a midnight UTC
// time before parsing.
@(private = "file")
is_date_only :: proc(text: string) -> bool {
	return len(text) == 10 && text[4] == '-' && text[7] == '-'
}

@(private = "file")
is_leap_year :: proc(year: int) -> bool {
	return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}
