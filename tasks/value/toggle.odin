package value

// toggle — value: true|false — a literal toggle. One immediate operand
// holds it as 0 or 1.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_toggle := schema.Schema {
	id          = .Toggle,
	name        = "value.toggle",
	description = "A literal toggle value.",
	input       = {{name = "value", description = "The toggle itself.", shape = .Toggle_Literal}},
	output      = {kind = .Toggle},
	validate    = validate_value_toggle,
	compile     = compile_value_toggle,
	typecheck   = typecheck_value_toggle,
	resolve     = resolve_value_toggle,
	verify      = verify_value_toggle,
	pure        = true,
}

validate_value_toggle :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_value_toggle)
	return {type = {kind = .Toggle}}
}

compile_value_toggle :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value: u32 = schema.toggle_of(object, "value") ? 1 : 0
	return schema.push(builder, schema_value_toggle.id, engine.immediate_operand(value))
}

typecheck_value_toggle :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 1) or_return
	value := engine.immediate(operands[0]) or_return
	if value > 1 {
		return .Invalid_Toggle
	}
	types[index] = {kind = .Toggle}
	return .None
}

resolve_value_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	return engine.operand_payload(operands[0]) != 0, .None
}

verify_value_toggle :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
