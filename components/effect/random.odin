package effect

// random — min, max: number components — outputs a number inside the range.
// Impure: the host draws it, and the engine verifies the host's answer —
// the canonical case of an output that can be unexpected. node.a and node.b
// are the bound nodes.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_effect_random := schema.Schema {
	id          = .Random,
	name        = "random",
	description = "Asks the host for a random number inside the range.",
	input       = {
		{name = "min", description = "The inclusive lower bound.", shape = .Component, produces = {kind = .Number}},
		{name = "max", description = "The inclusive upper bound.", shape = .Component, produces = {kind = .Number}},
	},
	output      = {kind = .Number},
	validate    = validate_effect_random,
	compile     = compile_effect_random,
	typecheck   = typecheck_effect_random,
	resolve     = resolve_effect_random,
	verify      = verify_effect_random,
	pure        = false,
}

validate_effect_random :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_effect_random)
	return {type = {kind = .Number}}
}

compile_effect_random :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	minimum := schema.field(builder, object, "min")
	maximum := schema.field(builder, object, "max")
	return schema.push(builder, schema_effect_random.id, engine.node_operand(minimum), engine.node_operand(maximum))
}

typecheck_effect_random :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_number_operands(program, node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_effect_random :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	// Validate the range before the effect, and check the host's answer
	// against it here where the bounds are in scope — verify_effect_random then
	// confirms the output's shape like every other component.
	minimum := engine.resolve_number_operand(running_engine, operands[0]) or_return
	maximum := engine.resolve_number_operand(running_engine, operands[1]) or_return
	if minimum > maximum {
		return nil, .Invalid_Range
	}
	host := running_engine.host
	if host.random == nil {
		return nil, .Effect_Failed
	}
	drawn, answered := host.random(host.user, minimum, maximum)
	if !answered || drawn < minimum || drawn > maximum {
		return nil, .Effect_Failed
	}
	return drawn, .None
}

verify_effect_random :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Number)
}
