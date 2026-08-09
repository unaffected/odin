package list

// sorted — list: list task, direction: choice["ascending","descending"] —
// outputs a toggle: whether the list's elements are homogeneous (all
// numbers or all texts) and already in the named order. Any other
// element type, or a list mixing types, is a run-time Type_Mismatch. An
// empty or single-element list is always sorted. node.a = list, node.b =
// the direction's choice index (immediate).

import "core:encoding/json"

import "../../schema"
import "../../engine"

// Choice names, in the order their index is encoded as the immediate
// operand. Keep in sync with the inline `choices` literal below by hand —
// see value.is_type's TYPE_CHOICES for why a global cannot be referenced
// from the schema literal directly.
DIRECTION_CHOICES := []string{"ascending", "descending"}

schema_list_sorted := schema.Schema {
	id          = .Sorted,
	name        = "list.sorted",
	description = "Whether a homogeneous list of numbers or texts is already in the named order.",
	input       = {
		{name = "list", description = "The list to check.", shape = .Task, produces = {kind = .List}},
		{name = "direction", description = "The expected order.", shape = .Choice, choices = {"ascending", "descending"}},
	},
	output      = {kind = .Toggle},
	validate    = validate_list_sorted,
	compile     = compile_list_sorted,
	typecheck   = typecheck_list_sorted,
	resolve     = resolve_list_sorted,
	verify      = verify_list_sorted,
	pure        = true,
}

validate_list_sorted :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_list_sorted)
	return {type = {kind = .Toggle}}
}

compile_list_sorted :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	list := schema.field(builder, object, "list")
	direction := schema.text_of(object, "direction")
	choice_index := u32(0)
	for choice, position in DIRECTION_CHOICES {
		if choice == direction {
			choice_index = u32(position)
			break
		}
	}
	return schema.push(builder, schema_list_sorted.id, engine.node_operand(list), engine.immediate_operand(choice_index))
}

typecheck_list_sorted :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	list := engine.node_ref(operands[0]) or_return
	if types[list].kind != .List && types[list].kind != .Any {
		return .Type_Error
	}
	choice_index := engine.immediate(operands[1]) or_return
	if choice_index >= u32(len(DIRECTION_CHOICES)) {
		return .Invalid_Operand
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_list_sorted :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	list_value := engine.resolve_operand(running_engine, operands[0]) or_return
	elements, list_is_list := list_value.([]engine.Value)
	if !list_is_list {
		return nil, .Type_Mismatch
	}
	if len(elements) <= 1 {
		return true, .None
	}
	ascending := engine.operand_payload(operands[1]) == 0

	if _, first_is_number := elements[0].(f64); first_is_number {
		previous := elements[0].(f64)
		for element in elements[1:] {
			current, is_number := element.(f64)
			if !is_number {
				return nil, .Type_Mismatch
			}
			if ascending && previous > current {
				return false, .None
			}
			if !ascending && previous < current {
				return false, .None
			}
			previous = current
		}
		return true, .None
	}

	if _, first_is_text := elements[0].(string); first_is_text {
		previous := elements[0].(string)
		for element in elements[1:] {
			current, is_text := element.(string)
			if !is_text {
				return nil, .Type_Mismatch
			}
			if ascending && previous > current {
				return false, .None
			}
			if !ascending && previous < current {
				return false, .None
			}
			previous = current
		}
		return true, .None
	}

	return nil, .Type_Mismatch
}

verify_list_sorted :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
