package guard

// equals — left, right: any components — outputs a toggle: are the two
// values deeply equal? Arrays compare element by element, objects property
// by property; a number is never equal to a string.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_guard_equals := schema.Schema {
	id          = .Equals,
	name        = "equals",
	description = "Whether two values are deeply equal.",
	input       = {
		{name = "left", description = "The left value.", shape = .Component, produces = {kind = .Any}},
		{name = "right", description = "The right value.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Toggle},
	validate    = validate_guard_equals,
	compile     = compile_guard_equals,
	typecheck   = typecheck_guard_equals,
	resolve     = resolve_guard_equals,
	verify      = verify_guard_equals,
	pure        = true,
}

validate_guard_equals :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_guard_equals)
	return {type = {kind = .Toggle}}
}

compile_guard_equals :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	left := schema.field(builder, object, "left")
	right := schema.field(builder, object, "right")
	return schema.push(builder, schema_guard_equals.id, engine.node_operand(left), engine.node_operand(right))
}

typecheck_guard_equals :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	operands := engine.expect_operands(program, node, 2) or_return
	_ = engine.node_ref(operands[0]) or_return
	_ = engine.node_ref(operands[1]) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_guard_equals :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	left := engine.resolve_operand(running_engine, operands[0]) or_return
	right := engine.resolve_operand(running_engine, operands[1]) or_return
	return engine.equal_values(left, right), .None
}

verify_guard_equals :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
