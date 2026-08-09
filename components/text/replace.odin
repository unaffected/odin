package text

// replace — text, match, replacement: text components; all: boolean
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
		{name = "text", description = "The text to search.", shape = .Component, produces = {kind = .Text}},
		{name = "match", description = "The text to find.", shape = .Component, produces = {kind = .Text}},
		{name = "replacement", description = "The text to substitute.", shape = .Component, produces = {kind = .Text}},
		{name = "all", description = "Replace every occurrence instead of the first.", shape = .Toggle_Literal, requirement = .Optional},
	},
	output      = {kind = .Text},
	validate    = validate_text_replace,
	compile     = compile_text_replace,
	typecheck   = typecheck_text_replace,
	resolve     = resolve_text_replace,
	verify      = verify_text_replace,
	pure        = true,
}

validate_text_replace :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_replace)
	return {type = {kind = .Text}}
}

compile_text_replace :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	subject := schema.field(builder, object, "text")
	match := schema.field(builder, object, "match")
	replacement := schema.field(builder, object, "replacement")
	return schema.push(
		builder,
		schema_text_replace.id,
		engine.node_operand(subject),
		engine.node_operand(match),
		engine.node_operand(replacement),
		engine.immediate_operand(schema.toggle_of(object, "all") ? 1 : 0),
	)
}

typecheck_text_replace :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 4) or_return
	for operand in operands[:3] {
		child := engine.node_ref(operand) or_return
		if types[child].kind != .Text && types[child].kind != .Any {
			return .Type_Error
		}
	}
	all := engine.immediate(operands[3]) or_return
	if all > 1 {
		return .Invalid_Toggle
	}
	types[index] = {kind = .Text}
	return .None
}

resolve_text_replace :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	subject := engine.resolve_string_operand(running_engine, operands[0]) or_return
	match := engine.resolve_string_operand(running_engine, operands[1]) or_return
	replacement := engine.resolve_string_operand(running_engine, operands[2]) or_return
	occurrences := engine.operand_payload(operands[3]) == 1 ? -1 : 1
	replaced, _ := strings.replace(subject, match, replacement, occurrences, context.temp_allocator)
	return replaced, .None
}

verify_text_replace :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Text)
}
