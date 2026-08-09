package value

// is_type — value: any task, kind: choice — outputs a toggle: whether
// the value's run-time type matches the named kind. Replaces the seven
// former per-kind guards (is_null, is_toggle, is_number, is_text,
// is_list, is_dictionary, is_any) with one kernel primitive; Task 5
// restores their names as ergonomic aliases of this task.

import "core:encoding/json"

import "../../schema"
import "../../engine"

// Choice names, in the order their index is encoded as the immediate
// operand. "any" matches every value.
//
// Order is load-bearing: the schema's inline `choices` literal below
// (input field "kind") must list these same seven names in this same
// order — it cannot reference this global directly (a global's
// initializer reading another non-constant global left this schema
// zero-valued at runtime, silently unregistering the task). Keep both
// lists in sync by hand.
TYPE_CHOICES := []string{"null", "toggle", "number", "text", "list", "dictionary", "any"}

schema_value_is_type := schema.Schema {
	id          = .Is_Type,
	name        = "value.is_type",
	description = "Whether the value's run-time type is the named kind.",
	input       = {
		{name = "value", description = "The value to test.", shape = .Task, produces = {kind = .Any}},
		// Keep in sync with TYPE_CHOICES above (same names, same order —
		// choice index becomes the immediate operand compile/typecheck/
		// resolve decode against TYPE_CHOICES).
		{name = "kind", description = "The type name to test for.", shape = .Choice, choices = {"null", "toggle", "number", "text", "list", "dictionary", "any"}},
	},
	output      = {kind = .Toggle},
	validate    = validate_value_is_type,
	compile     = compile_value_is_type,
	typecheck   = typecheck_value_is_type,
	resolve     = resolve_value_is_type,
	verify      = verify_value_is_type,
	pure        = true,
}

validate_value_is_type :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_is_type)
	return {type = {kind = .Toggle}}
}

compile_value_is_type :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	kind := schema.text_of(object, "kind")
	choice_index := u32(0)
	for choice, position in TYPE_CHOICES {
		if choice == kind {
			choice_index = u32(position)
			break
		}
	}
	return schema.push(builder, schema_value_is_type.id, engine.node_operand(value), engine.immediate_operand(choice_index))
}

typecheck_value_is_type :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	_ = engine.node_ref(operands[0]) or_return
	choice_index := engine.immediate(operands[1]) or_return
	if choice_index >= u32(len(TYPE_CHOICES)) {
		return .Invalid_Operand
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_is_type :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	choice_index := engine.operand_payload(operands[1])
	kind := TYPE_CHOICES[choice_index]
	if kind == "any" {
		return true, .None
	}
	return engine.type_name_of(value) == kind, .None
}

verify_value_is_type :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
