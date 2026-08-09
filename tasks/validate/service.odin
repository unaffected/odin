package validate

// service — resource: literal text, checks: [Task -> Dictionary] — the
// batched, host-backed record-service check. One node = one resource = one
// host call: the rules->program compiler groups every service rule for a
// target resource into a single validate.service node so the host never
// takes more than one storage round trip per resource per run. Each check
// is a dictionary built with value.dictionary: {rule: text, field: text,
// path: text, value: any, parameters?: dictionary}. Impure — it always
// calls the host and, on a per-check failure, appends a Finding — so this
// node is never folded.
//
// node operands: [0] resource (text ref), [1..] one node ref per check,
// each resolving to a Dictionary. node.count is 1 + len(checks).
//
// resolve: resolves every check dictionary, marshals them into
// []engine.Service_Check (temp allocator), makes exactly one host.service
// call, then for each check the host marked failed, appends a finding at
// that check's path with that check's rule and parameters. Output: whether
// every check passed.
//
// This validator fails closed on three branches, never open:
//   1. a nil host.service proc         -> .Missing_Capability
//   2. ok = false from host.service    -> .Missing_Capability
//   3. len(passed) != len(checks)      -> .Effect_Failed
// The third is the host answering a batch of a different length from the
// one it was handed. That is a broken host contract, not a validation
// outcome: the answers cannot be matched to the checks that produced
// them, so the run is refused rather than an alignment guessed and
// checks nobody actually ran reported as passing.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_service := schema.Schema {
	id          = .Service_Check,
	name        = "validate.service",
	description = "Runs a batch of record-service checks against one resource through the host, in a single round trip.",
	input       = {
		{name = "resource", description = "The target resource name.", shape = .Text_Literal},
		{
			name = "checks",
			description = "One dictionary per check: {rule, field, path, value, parameters?}.",
			shape = .Task_List,
			produces = {kind = .Dictionary},
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_validate_service,
	compile     = compile_validate_service,
	typecheck   = typecheck_validate_service,
	resolve     = resolve_validate_service,
	verify      = verify_validate_service,
	pure        = false,
}

validate_validate_service :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_validate_service)
	return {type = {kind = .Toggle}}
}

compile_validate_service :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	resource := schema.intern(builder, schema.text_of(object, "resource"))
	checks := schema.list_field(builder, object, "checks")

	operands := make([dynamic]u32, 0, len(checks) + 1, context.temp_allocator)
	append(&operands, engine.text_operand(resource))
	append(&operands, ..checks)
	return schema.push(builder, schema_validate_service.id, ..operands[:])
}

typecheck_validate_service :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count < 1 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	_ = engine.text_ref(operands[0]) or_return

	for operand in operands[1:] {
		check := engine.node_ref(operand) or_return
		if types[check].kind != .Dictionary && types[check].kind != .Any {
			return .Type_Error
		}
	}

	types[index] = {kind = .Toggle}
	return .None
}

resolve_validate_service :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	resource := engine.operand_text(running_engine, operands[0]) or_return

	check_count := len(operands) - 1
	checks := make([]engine.Service_Check, check_count, context.temp_allocator)
	paths := make([]string, check_count, context.temp_allocator)

	for position in 0 ..< check_count {
		check_value := engine.resolve_operand(running_engine, operands[1 + position]) or_return
		check_dictionary, is_dictionary := check_value.(map[string]engine.Value)
		if !is_dictionary {
			return nil, .Type_Mismatch
		}

		rule, rule_is_text := check_dictionary["rule"].(string)
		field, field_is_text := check_dictionary["field"].(string)
		path, path_is_text := check_dictionary["path"].(string)
		if !rule_is_text || !field_is_text || !path_is_text {
			return nil, .Type_Mismatch
		}

		parameters: map[string]engine.Value
		if parameters_value, present := check_dictionary["parameters"]; present && parameters_value != nil {
			parameters_map, parameters_is_dictionary := parameters_value.(map[string]engine.Value)
			if !parameters_is_dictionary {
				return nil, .Type_Mismatch
			}
			parameters = parameters_map
		}

		checks[position] = engine.Service_Check {
			rule       = rule,
			field      = field,
			value      = check_dictionary["value"],
			parameters = parameters,
		}
		paths[position] = path
	}

	host := running_engine.host
	if host.service == nil {
		return nil, .Missing_Capability
	}
	passed, ok := host.service(host.user, resource, checks)
	if !ok {
		return nil, .Missing_Capability
	}
	if len(passed) != check_count {
		// The host answered a batch shaped differently from the checks it
		// was given — a contract violation, not a validation outcome.
		return nil, .Effect_Failed
	}

	all_passed := true
	for position in 0 ..< check_count {
		if !passed[position] {
			all_passed = false
			// append_finding clones path/rule/parameters into its own
			// pinned allocator; checks[position].parameters here is a
			// temp-allocated resolved Value we neither own past this call
			// nor need to delete.
			engine.append_finding(running_engine, paths[position], checks[position].rule, false, checks[position].parameters)
		}
	}
	return all_passed, .None
}

verify_validate_service :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
