package literal

// string — value: string — a literal string. node.a is its index in the
// string table.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_literal_string := blueprint.Specification {
	id          = .String,
	name        = "string",
	description = "A literal string value.",
	input       = {{name = "value", description = "The string itself.", shape = .String_Literal}},
	output      = {kind = .String},
	validate    = validate_literal_string,
	compile     = compile_literal_string,
	typecheck   = typecheck_literal_string,
	resolve     = resolve_literal_string,
	verify      = verify_literal_string,
	pure        = true,
	layout      = .Leaf,
}

validate_literal_string :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_literal_string)
	return {type = {kind = .String}}
}

compile_literal_string :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.string_of(object, "value")
	return blueprint.push(builder, {kind = specification_literal_string.id, a = blueprint.intern(builder, value)})
}

typecheck_literal_string :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= u32(len(program.strings)) {
		return .Invalid_String
	}
	types[index] = {kind = .String}
	return .None
}

resolve_literal_string :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	if node.a >= u32(len(running_machine.program.strings)) {
		return nil, .Invalid_Node
	}
	return running_machine.program.strings[node.a], .None
}

verify_literal_string :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
