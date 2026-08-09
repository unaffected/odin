package validate

// rule — check: toggle task, path: text task, rule: literal text,
// negated?: toggle literal (default false), parameters?: dictionary
// task — the bridge from a predicate to a structured Finding. It runs
// check and compares it against what negated expects: passed = check !=
// negated (negation inverts the expectation — a "not empty" rule negates
// an "is empty" check). When the rule fails, it appends a Finding to the
// engine's bag instead of failing the run, so a whole document's problems
// can be collected in one pass. Impure — appending is a side effect, so
// this node is never folded — and its output is the pass/fail toggle, so
// it composes under flow.conditional and logic.all/some/none like any
// other predicate.
//
// node operands: [0] check (node ref), [1] path (node ref, dynamic so
// list.each-style callers can build "items.2.quantity"), [2] rule (text
// ref), [3] negated (immediate 0/1), [4] parameters (node ref, optional —
// node.count is 4 or 5).
//
// Resolution order matters: path first, then parameters (if present),
// then check — each may be an impure task (context.get, a nested rule,
// ...), so the order authored here is the order the engine actually runs
// them in.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_validate_rule := schema.Schema {
	id          = .Rule,
	name        = "validate.rule",
	description = "Runs a predicate and appends a structured finding when it fails.",
	input       = {
		{name = "check", description = "The predicate to run.", shape = .Task, produces = {kind = .Toggle}},
		{name = "path", description = "The value path the finding points at.", shape = .Task, produces = {kind = .Text}},
		{name = "rule", description = "The rule id.", shape = .Text_Literal},
		{name = "negated", description = "Whether the rule passes when check is false.", shape = .Toggle_Literal, requirement = .Optional},
		{name = "parameters", description = "Template parameters for the finding.", shape = .Task, produces = {kind = .Dictionary}, requirement = .Optional},
	},
	output      = {kind = .Toggle},
	validate    = validate_validate_rule,
	compile     = compile_validate_rule,
	typecheck   = typecheck_validate_rule,
	resolve     = resolve_validate_rule,
	verify      = verify_validate_rule,
	pure        = false, // appends to the engine's finding bag — never folded
}

validate_validate_rule :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_validate_rule)
	return {type = {kind = .Toggle}}
}

compile_validate_rule :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	check := schema.field(builder, object, "check")
	path := schema.field(builder, object, "path")
	rule := schema.intern(builder, schema.text_of(object, "rule"))
	negated: u32 = schema.toggle_of(object, "negated") ? 1 : 0
	if parameters, present := schema.optional_field(builder, object, "parameters"); present {
		return schema.push(
			builder,
			schema_validate_rule.id,
			engine.node_operand(check),
			engine.node_operand(path),
			engine.text_operand(rule),
			engine.immediate_operand(negated),
			engine.node_operand(parameters),
		)
	}
	return schema.push(
		builder,
		schema_validate_rule.id,
		engine.node_operand(check),
		engine.node_operand(path),
		engine.text_operand(rule),
		engine.immediate_operand(negated),
	)
}

typecheck_validate_rule :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count != 4 && node.count != 5 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)

	check := engine.node_ref(operands[0]) or_return
	if types[check].kind != .Toggle && types[check].kind != .Any {
		return .Type_Error
	}

	path := engine.node_ref(operands[1]) or_return
	if types[path].kind != .Text && types[path].kind != .Any {
		return .Type_Error
	}

	_ = engine.text_ref(operands[2]) or_return

	negated := engine.immediate(operands[3]) or_return
	if negated > 1 {
		return .Invalid_Toggle
	}

	if node.count == 5 {
		parameters := engine.node_ref(operands[4]) or_return
		if types[parameters].kind != .Dictionary && types[parameters].kind != .Any {
			return .Type_Error
		}
	}

	types[index] = {kind = .Toggle}
	return .None
}

resolve_validate_rule :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return

	path := engine.resolve_string_operand(running_engine, operands[1]) or_return

	parameters: map[string]engine.Value
	if len(operands) == 5 {
		parameters_value := engine.resolve_operand(running_engine, operands[4]) or_return
		parameters_map, is_dictionary := parameters_value.(map[string]engine.Value)
		if !is_dictionary {
			return nil, .Type_Mismatch
		}
		parameters = parameters_map
	}

	check_value := engine.resolve_boolean_operand(running_engine, operands[0]) or_return

	rule := engine.operand_text(running_engine, operands[2]) or_return
	negated := engine.operand_payload(operands[3]) != 0
	passed := check_value != negated
	if !passed {
		// append_finding clones path/rule/parameters into its own pinned
		// allocator; parameters here is a temp-allocated resolved Value we
		// neither own past this call nor need to delete — see its doc
		// comment on the ownership contract.
		engine.append_finding(running_engine, path, rule, negated, parameters)
	}
	return passed, .None
}

verify_validate_rule :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	return engine.verify_output(result, .Toggle)
}
