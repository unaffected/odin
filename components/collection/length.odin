package collection

// length — value: text, list, or dictionary component — outputs a number:
// the rune count of text, the element count of a list, the entry
// count of a dictionary. This is the measuring half of every size rule: pair
// it with the number guards ("between" over "length") instead of asking for
// a family of length_between-style components.

import "core:encoding/json"
import "core:unicode/utf8"

import "../../schema"
import "../../engine"

schema_collection_length := schema.Schema {
	id          = .Length,
	name        = "length",
	description = "The length of text, a list, or a dictionary.",
	input       = {{name = "value", description = "The text, list, or dictionary to measure.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Number},
	validate    = validate_collection_length,
	compile     = compile_collection_length,
	typecheck   = typecheck_collection_length,
	resolve     = resolve_collection_length,
	verify      = verify_collection_length,
	pure        = true,
}

validate_collection_length :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_collection_length)
	if checked[0].present && !checked[0].produced.poisoned {
		#partial switch checked[0].produced.type.kind {
		case .Null, .Toggle, .Number:
			schema.report_not_measurable(report, path, schema_collection_length.name, "value", checked[0].produced.type)
			return schema.POISONED
		}
	}
	return {type = {kind = .Number}}
}

compile_collection_length :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_collection_length.id, engine.node_operand(value))
}

typecheck_collection_length :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 1) or_return
	value := engine.node_ref(operands[0]) or_return
	#partial switch types[value].kind {
	case .Null, .Toggle, .Number:
		return .Type_Error
	}
	types[index] = {kind = .Number}
	return .None
}

resolve_collection_length :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	switch measured in value {
	case string:
		return f64(utf8.rune_count_in_string(measured)), .None
	case []engine.Value:
		return f64(len(measured)), .None
	case map[string]engine.Value:
		return f64(len(measured)), .None
	case bool, f64:
		return nil, .Type_Mismatch
	}
	return nil, .Type_Mismatch
}

verify_collection_length :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
