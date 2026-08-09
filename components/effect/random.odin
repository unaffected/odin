package effect

// random — min, max: number components — outputs a number inside the range.
// Impure: the host draws it, and the machine verifies the host's answer —
// the canonical case of an output that can be unexpected. node.a and node.b
// are the bound nodes.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_effect_random := blueprint.Specification {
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
	layout      = .Two,
}

validate_effect_random :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_effect_random)
	return {type = {kind = .Number}}
}

compile_effect_random :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	minimum := blueprint.emit_field(builder, object, "min")
	maximum := blueprint.emit_field(builder, object, "max")
	return blueprint.push(builder, {kind = specification_effect_random.id, a = minimum, b = maximum})
}

typecheck_effect_random :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_number_operands(node, index, types) or_return
	types[index] = {kind = .Number}
	return .None
}

resolve_effect_random :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	// Validate the range before the effect, and check the host's answer
	// against it here where the bounds are in scope — verify_effect_random then
	// confirms the output's shape like every other component.
	minimum := machine.resolve_number_operand(running_machine, node.a) or_return
	maximum := machine.resolve_number_operand(running_machine, node.b) or_return
	if minimum > maximum {
		return nil, .Invalid_Range
	}
	host := running_machine.host
	if host.random == nil {
		return nil, .Effect_Failed
	}
	drawn, answered := host.random(host.user, minimum, maximum)
	if !answered || drawn < minimum || drawn > maximum {
		return nil, .Effect_Failed
	}
	return drawn, .None
}

verify_effect_random :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Number)
}
