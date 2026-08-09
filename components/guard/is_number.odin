package guard

// is_number — value: any component — outputs a toggle: whether the value is a number.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_is_number := schema.Schema {
	id          = .Is_Number,
	name        = "is_number",
	description = "Whether the value is a number.",
	input       = {{name = "value", description = "The value to examine.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Toggle},
	validate    = validate_guard_is_number,
	compile     = compile_guard_is_number,
	typecheck   = typecheck_guard_is_number,
	resolve     = resolve_guard_is_number,
	verify      = verify_guard_is_number,
	pure        = true,
}

validate_guard_is_number :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_is_number)
	return {type = {kind = .Toggle}}
}

compile_guard_is_number :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_guard_is_number.id, engine.node_operand(value))
}

typecheck_guard_is_number :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_any_operand(program, node) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_is_number :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return
	_, is_number_value := value.(f64)
	return is_number_value, .None
}

verify_guard_is_number :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
