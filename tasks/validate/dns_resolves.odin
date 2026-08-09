package validate

// dns_resolves — value: text task — whether the domain resolves in DNS,
// answered by the host. A plain impure predicate: wrap it in validate.rule
// for a structured finding, like every other predicate.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_dns_resolves := schema.Schema {
	id          = .Dns_Resolve,
	name        = "validate.dns_resolves",
	description = "Whether the domain resolves in DNS, answered by the host.",
	input       = {{name = "value", description = "The domain to resolve.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_validate_dns_resolves,
	compile     = compile_validate_dns_resolves,
	typecheck   = typecheck_validate_dns_resolves,
	resolve     = resolve_validate_dns_resolves,
	verify      = verify_validate_dns_resolves,
	pure        = false,
}

validate_validate_dns_resolves :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_validate_dns_resolves)
	return {type = {kind = .Toggle}}
}

compile_validate_dns_resolves :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	return schema.push(builder, schema_validate_dns_resolves.id, engine.node_operand(value))
}

typecheck_validate_dns_resolves :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	engine.typecheck_string_operand(program, node, index, types) or_return
	types[index] = {kind = .Toggle}
	return .None
}

resolve_validate_dns_resolves :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	domain := engine.resolve_string_operand(running_engine, operands[0]) or_return

	host := running_engine.host
	if host.dns_resolve == nil {
		return nil, .Missing_Capability
	}
	resolved, ok := host.dns_resolve(host.user, domain)
	if !ok {
		return nil, .Missing_Capability
	}
	return resolved, .None
}

verify_validate_dns_resolves :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
