package text

// replace — text, match, replacement: string components; all: boolean
// literal, default false — outputs text with the first occurrence of match
// replaced (or every occurrence when all is true), matching JavaScript's
// String.replace default. node.a = text, node.b = match, node.c =
// replacement; node.value = 1 when all.

import "core:encoding/json"
import "core:strings"

import "../../schema"
import "../../engine"

schema_text_replace := schema.Schema {
	id          = .Replace,
	name        = "replace",
	description = "Replaces the first (or every) occurrence of a match inside a text.",
	input       = {
		{name = "text", description = "The text to search.", shape = .Component, produces = {kind = .String}},
		{name = "match", description = "The text to find.", shape = .Component, produces = {kind = .String}},
		{name = "replacement", description = "The text to substitute.", shape = .Component, produces = {kind = .String}},
		{name = "all", description = "Replace every occurrence instead of the first.", shape = .Boolean_Literal, requirement = .Optional},
	},
	output      = {kind = .String},
	validate    = validate_text_replace,
	compile     = compile_text_replace,
	typecheck   = typecheck_text_replace,
	resolve     = resolve_text_replace,
	verify      = verify_text_replace,
	pure        = true,
	layout      = .Three,
}

validate_text_replace :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_replace)
	return {type = {kind = .String}}
}

compile_text_replace :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	subject := schema.field(builder, object, "text")
	match := schema.field(builder, object, "match")
	replacement := schema.field(builder, object, "replacement")
	return schema.push(
		builder,
		{
			kind = schema_text_replace.id,
			a = subject,
			b = match,
			c = replacement,
			value = schema.boolean_of(object, "all") ? 1 : 0,
		},
	)
}

typecheck_text_replace :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand_trio(node, index, types) or_return
	if node.value != 0 && node.value != 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .String}
	return .None
}

resolve_text_replace :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	subject := engine.resolve_string_operand(running_engine, node.a) or_return
	match := engine.resolve_string_operand(running_engine, node.b) or_return
	replacement := engine.resolve_string_operand(running_engine, node.c) or_return
	occurrences := node.value == 1 ? -1 : 1
	replaced, _ := strings.replace(subject, match, replacement, occurrences, context.temp_allocator)
	return replaced, .None
}

verify_text_replace :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .String)
}
