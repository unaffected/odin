package guard

// positive — value: number component — outputs a toggle: Whether the number exceeds zero.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_positive := schema.Schema {
	id          = .Positive,
	name        = "positive",
	description = "Whether the number exceeds zero.",
	input       = {{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}}},
	output      = {kind = .Toggle},
	validate    = validate_guard_positive,
	compile     = compile_guard_positive,
	typecheck   = typecheck_guard_positive,
	resolve     = resolve_guard_positive,
	verify      = verify_guard_positive,
	pure        = true,
}

validate_guard_positive :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_positive)
	return {type = {kind = .Toggle}}
}

compile_guard_positive :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_guard_positive.id, engine.node_operand(value))
}

typecheck_guard_positive :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_positive :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_number_operand(running_engine, operands[0]) or_return
	return value > 0, .None
}

verify_guard_positive :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
