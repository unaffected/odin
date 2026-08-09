package guard

// integer — value: number component — outputs a boolean: Whether the number is a whole number.

import "core:encoding/json"
import "core:math"

import "../../schema"
import "../../engine"

schema_guard_integer := schema.Schema {
	id          = .Integer,
	name        = "integer",
	description = "Whether the number is a whole number.",
	input       = {{name = "value", description = "The number to test.", shape = .Component, produces = {kind = .Number}}},
	output      = {kind = .Boolean},
	validate    = validate_guard_integer,
	compile     = compile_guard_integer,
	typecheck   = typecheck_guard_integer,
	resolve     = resolve_guard_integer,
	verify      = verify_guard_integer,
	pure        = true,
	layout      = .One,
}

validate_guard_integer :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_integer)
	return {type = {kind = .Boolean}}
}

compile_guard_integer :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, {kind = schema_guard_integer.id, a = value})
}

typecheck_guard_integer :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operand(node, index, types) or_return
	types[index] = {kind = .Boolean}
	return .None
}

resolve_guard_integer :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	value := engine.resolve_number_operand(running_engine, node.a) or_return
	return math.floor(value) == value && !math.is_inf(value), .None
}

verify_guard_integer :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Boolean)
}
