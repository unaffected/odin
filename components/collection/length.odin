package collection

// length — value: string, array, or object component — outputs a number:
// the rune count of a string, the element count of an array, the entry
// count of an object. This is the measuring half of every size rule: pair
// it with the number guards ("between" over "length") instead of asking for
// a family of length_between-style components.

import "core:encoding/json"
import "core:unicode/utf8"

import "../../blueprint"
import "../../machine"

specification_collection_length := blueprint.Specification {
	id          = .Length,
	name        = "length",
	description = "The length of a string, array, or object.",
	input       = {{name = "value", description = "The string, array, or object to measure.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Number},
	validate    = validate_collection_length,
	compile     = compile_collection_length,
	typecheck   = typecheck_collection_length,
	resolve     = resolve_collection_length,
	verify      = verify_collection_length,
	pure        = true,
	layout      = .One,
}

validate_collection_length :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	checked := blueprint.validate_fields(report, object, path, specification_collection_length)
	if checked[0].present && !checked[0].produced.poisoned {
		#partial switch checked[0].produced.type.kind {
		case .Null, .Boolean, .Number:
			blueprint.report_not_measurable(report, path, specification_collection_length.name, "value", checked[0].produced.type)
			return blueprint.POISONED
		}
	}
	return {type = {kind = .Number}}
}

compile_collection_length :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_collection_length.id, a = value})
}

typecheck_collection_length :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	#partial switch types[node.a].kind {
	case .Null, .Boolean, .Number:
		return .Type_Error
	}
	types[index] = {kind = .Number}
	return .None
}

resolve_collection_length :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve(running_machine, node.a) or_return
	switch measured in value {
	case string:
		return f64(utf8.rune_count_in_string(measured)), .None
	case []machine.Value:
		return f64(len(measured)), .None
	case map[string]machine.Value:
		return f64(len(measured)), .None
	case bool, f64:
		return nil, .Type_Mismatch
	}
	return nil, .Type_Mismatch
}

verify_collection_length :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
