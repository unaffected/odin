package text

// replace — text, match, replacement: string components; all: boolean
// literal, default false — outputs text with the first occurrence of match
// replaced (or every occurrence when all is true), matching JavaScript's
// String.replace default. node.a = text, node.b = match, node.c =
// replacement; node.value = 1 when all.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_text_replace := blueprint.Specification {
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

validate_text_replace :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_text_replace)
	return {type = {kind = .String}}
}

compile_text_replace :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	subject := blueprint.emit_field(builder, object, "text")
	match := blueprint.emit_field(builder, object, "match")
	replacement := blueprint.emit_field(builder, object, "replacement")
	return blueprint.push(
		builder,
		{
			kind = specification_text_replace.id,
			a = subject,
			b = match,
			c = replacement,
			value = blueprint.boolean_of(object, "all") ? 1 : 0,
		},
	)
}

typecheck_text_replace :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_operand_trio(node, index, types) or_return
	if node.value != 0 && node.value != 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .String}
	return .None
}

resolve_text_replace :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve_string_operand(running_machine, node.a) or_return
	match := machine.resolve_string_operand(running_machine, node.b) or_return
	replacement := machine.resolve_string_operand(running_machine, node.c) or_return
	occurrences := node.value == 1 ? -1 : 1
	replaced, _ := strings.replace(subject, match, replacement, occurrences, context.temp_allocator)
	return replaced, .None
}

verify_text_replace :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
