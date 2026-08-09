package logic

// not — condition: toggle task — outputs a toggle: the opposite of the
// condition. A composite: it compiles to logic.none([condition]) and does
// not exist at run time.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_logic_not := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "logic.not",
	description = "Whether the condition is false.",
	input       = {{name = "condition", description = "The condition to negate.", shape = .Task, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_logic_not,
	compile     = compile_logic_not,
}

validate_logic_not :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_logic_not)
	return {type = {kind = .Toggle}}
}

compile_logic_not :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	condition := schema.field(builder, object, "condition")
	return schema.push(builder, .None, engine.node_operand(condition))
}
