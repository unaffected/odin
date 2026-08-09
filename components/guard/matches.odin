package guard

// matches — value: string component, pattern: literal regex string — outputs
// a boolean: does the pattern match anywhere in the string? Anchor with ^
// and $ for a whole-string match. The pattern is checked at author time (a
// bad regex is a reported problem, with a path) and again at load time, so
// resolution never meets a pattern that does not compile. node.a is the
// value node, node.b is the pattern string index.

import "core:encoding/json"
import "core:text/regex"

import "../../blueprint"
import "../../machine"

// One set of flags everywhere: what validates is exactly what runs.
// No_Capture because only the yes/no answer is ever used.
PATTERN_FLAGS :: regex.Flags{.Unicode, .No_Capture}

specification_guard_matches := blueprint.Specification {
	id          = .Matches,
	name        = "matches",
	description = "Whether the regular expression matches the string.",
	input       = {
		{name = "value", description = "The string to test.", shape = .Component, produces = {kind = .String}},
		{name = "pattern", description = "The regular expression to match with.", shape = .String_Literal},
	},
	output      = {kind = .Boolean},
	validate    = validate_guard_matches,
	compile     = compile_guard_matches,
	typecheck   = typecheck_guard_matches,
	resolve     = resolve_guard_matches,
	verify      = verify_guard_matches,
	pure        = true,
	layout      = .One,
}

validate_guard_matches :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_guard_matches)
	if checked[1].present && !checked[1].produced.poisoned {
		pattern := blueprint.string_of(object, "pattern")
		expression, compile_error := regex.create(pattern, PATTERN_FLAGS, context.temp_allocator, context.temp_allocator)
		if compile_error != nil {
			blueprint.report_invalid_pattern(report, path, specification_guard_matches.name, "pattern", pattern)
			return blueprint.POISONED
		}
		regex.destroy(expression, context.temp_allocator)
	}
	return {type = {kind = .Boolean}}
}

compile_guard_matches :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	pattern := blueprint.string_of(object, "pattern")
	return blueprint.push(builder, {kind = specification_guard_matches.id, a = value, b = blueprint.intern(builder, pattern)})
}

typecheck_guard_matches :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .String {
		return .Type_Error
	}
	if node.b >= u32(len(program.strings)) {
		return .Invalid_String
	}
	expression, compile_error := regex.create(program.strings[node.b], PATTERN_FLAGS, context.temp_allocator, context.temp_allocator)
	if compile_error != nil {
		return .Invalid_Pattern
	}
	regex.destroy(expression, context.temp_allocator)
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_matches :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve_string_operand(running_machine, node.a) or_return
	if node.b >= u32(len(running_machine.program.strings)) {
		return nil, .Invalid_Node
	}
	expression, compile_error := regex.create(
		running_machine.program.strings[node.b],
		PATTERN_FLAGS,
		context.temp_allocator,
		context.temp_allocator,
	)
	if compile_error != nil {
		// Typecheck compiled this same pattern at load time, so this is a
		// corrupted machine state, not a user mistake.
		return nil, .Invalid_Node
	}
	defer regex.destroy(expression, context.temp_allocator)
	_, matched := regex.match(expression, value, context.temp_allocator, context.temp_allocator)
	return matched, .None
}

verify_guard_matches :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
