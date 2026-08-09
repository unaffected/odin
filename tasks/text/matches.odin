package text

// matches — value: text task, pattern: literal regex string — outputs
// a boolean: does the pattern match anywhere in the string? Anchor with ^
// and $ for a whole-string match. The pattern is checked at author time (a
// bad regex is a reported problem, with a path) and again at load time, so
// resolution never meets a pattern that does not compile. node.a is the
// value node, node.b is the pattern string index.

import "core:encoding/json"
import "core:text/regex"

import "../../schema"
import "../../engine"

// One set of flags everywhere: what validates is exactly what runs.
// No_Capture because only the yes/no answer is ever used.
PATTERN_FLAGS :: regex.Flags{.Unicode, .No_Capture}

schema_text_matches := schema.Schema {
	id          = .Matches,
	name        = "text.matches",
	description = "Whether the regular expression matches the text.",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		{name = "pattern", description = "The regular expression to match with.", shape = .Text_Literal},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_matches,
	compile     = compile_text_matches,
	typecheck   = typecheck_text_matches,
	resolve     = resolve_text_matches,
	verify      = verify_text_matches,
	pure        = true,
}

validate_text_matches :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_text_matches)
	if checked[1].present && !checked[1].produced.poisoned {
		pattern := schema.text_of(object, "pattern")
		expression, compile_error := regex.create(pattern, PATTERN_FLAGS, context.temp_allocator, context.temp_allocator)
		if compile_error != nil {
			schema.report_invalid_pattern(report, path, schema_text_matches.name, "pattern", pattern)
			return schema.POISONED
		}
		regex.destroy(expression, context.temp_allocator)
	}
	return {type = {kind = .Toggle}}
}

compile_text_matches :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	pattern := schema.text_of(object, "pattern")
	return schema.push(builder, schema_text_matches.id, engine.node_operand(value), engine.text_operand(schema.intern(builder, pattern)))
}

typecheck_text_matches :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	value := engine.node_ref(operands[0]) or_return
	if types[value].kind != .Text && types[value].kind != .Any {
		return .Type_Error
	}
	pattern := engine.text_ref(operands[1]) or_return
	expression, compile_error := regex.create(program.strings[pattern], PATTERN_FLAGS, context.temp_allocator, context.temp_allocator)
	if compile_error != nil {
		return .Invalid_Pattern
	}
	regex.destroy(expression, context.temp_allocator)
	types[index] = {kind = .Toggle}
	return .None
}

resolve_text_matches :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_string_operand(running_engine, operands[0]) or_return
	pattern := engine.operand_text(running_engine, operands[1]) or_return
	expression, compile_error := regex.create(
		pattern,
		PATTERN_FLAGS,
		context.temp_allocator,
		context.temp_allocator,
	)
	if compile_error != nil {
		// Typecheck compiled this same pattern at load time, so this is a
		// corrupted engine state, not a user mistake.
		return nil, .Invalid_Node
	}
	defer regex.destroy(expression, context.temp_allocator)
	_, matched := regex.match(expression, value, context.temp_allocator, context.temp_allocator)
	return matched, .None
}

verify_text_matches :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
