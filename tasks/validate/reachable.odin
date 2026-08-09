package validate

// reachable — value: text task — whether an HTTP HEAD/GET of the URL
// answers at all, answered by the host. A plain impure predicate: wrap it
// in validate.rule for a structured finding, like every other predicate.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_reachable := schema.Schema {
	id          = .Reachable,
	name        = "validate.reachable",
	description = "Whether an HTTP request to the URL answers at all, answered by the host.",
	input       = {{name = "value", description = "The URL to reach.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_validate_reachable,
	compile     = compile_validate_reachable,
	typecheck   = typecheck_validate_reachable,
	resolve     = resolve_validate_reachable,
	verify      = verify_validate_reachable,
	pure        = false,
}

validate_validate_reachable :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_validate_reachable)
	return {type = {kind = .Toggle}}
}

compile_validate_reachable :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_validate_reachable.id, engine.node_operand(value))
}

typecheck_validate_reachable :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_validate_reachable :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	url := engine.resolve_string_operand(running_engine, operands[0]) or_return

	host := running_engine.host
	if host.reachable == nil {
		return nil, .Missing_Capability
	}
	answered, ok := host.reachable(host.user, url)
	if !ok {
		return nil, .Missing_Capability
	}
	return answered, .None
}

verify_validate_reachable :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
