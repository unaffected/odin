package value

// verify — value: any task, schema: a dictionary task in the MCP style —
// the opt-in gate on untrusted values. It checks the value against the
// schema and either hands it back unchanged or fails the run with
// .Verification_Failed, leaving one finding per mismatch in the engine's
// bag. Impure: it appends findings, so it is never folded, and the value
// it guards is almost always impure anyway.
//
// Injection policy is an authoring-layer concern. Neither the compiler nor
// the engine wraps anything in verify automatically — the config builder
// decides which untrusted outputs get a gate. This task is only the gate.
//
// Two node forms, chosen by node.flags (see engine/spec.odin for the
// spec word layout and the shared finding rules):
//
//   flags 0 (static)   operands [0] value node ref, [1..] the flat spec
//                      words the authored schema compiled into. The schema
//                      is literal — its whole subtree is value.dictionary /
//                      value.list / value.text / value.number /
//                      value.toggle / value.null — so it compiles away
//                      entirely: no schema nodes, no run-time
//                      interpretation, and the schema's structural type
//                      becomes this task's output type. Downstream of a
//                      verified impure call, static typing returns.
//
//   flags 1 (dynamic)  operands [0] value node ref, [1] schema node ref.
//                      The schema is computed (read from context, fetched,
//                      assembled), so it is interpreted at run time and the
//                      output type stays Any.
//
// An authored schema that is literal but not schema-shaped is an authoring
// mistake, not a run-time one: it is reported as invalid_verify_schema.

import "core:encoding/json"
import "core:slice"

import "../../schema"
import "../../engine"

schema_value_verify := schema.Schema {
	id          = .Verify,
	name        = "value.verify",
	description = "Checks a value against a schema and fails the run when it does not match.",
	input       = {
		{name = "value", description = "The value to check.", shape = .Task, produces = {kind = .Any}},
		{name = "schema", description = "The schema to check it against.", shape = .Task, produces = {kind = .Dictionary}},
	},
	output      = {kind = .Any},
	validate    = validate_value_verify,
	compile     = compile_value_verify,
	typecheck   = typecheck_value_verify,
	resolve     = resolve_value_verify,
	verify      = verify_value_verify,
	pure        = false, // appends findings — never folded
}

validate_value_verify :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_value_verify)
	if !checked[0].present || checked[0].produced.poisoned {
		return schema.POISONED
	}
	if !checked[1].present || checked[1].produced.poisoned {
		return schema.POISONED
	}
	literal, is_literal := literal_value_of(object["schema"])
	if !is_literal {
		// A computed schema: the shape is only knowable at run time.
		return {type = {kind = .Any}}
	}
	type, is_schema := engine.type_of_schema_value(literal)
	if !is_schema {
		schema.report_invalid_verify_schema(report, path, schema_value_verify.name, "schema")
		return schema.POISONED
	}
	return {type = type}
}

compile_value_verify :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	// Compile re-walks the authored JSON: no state passes between validate
	// and compile, so static-ness is decided the same way twice.
	if literal, is_literal := literal_value_of(object["schema"]); is_literal {
		if _, is_schema := engine.type_of_schema_value(literal); is_schema {
			words := make([dynamic]u32, 0, 8, context.temp_allocator)
			append(&words, engine.node_operand(value))
			append_spec_words(builder, &words, literal, "", false)
			return schema.push(builder, schema_value_verify.id, ..words[:])
		}
	}
	definition := schema.field(builder, object, "schema")
	index := schema.push(builder, schema_value_verify.id, engine.node_operand(value), engine.node_operand(definition))
	schema.set_flags(builder, index, engine.VERIFY_DYNAMIC_SCHEMA)
	return index
}

typecheck_value_verify :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count < 2 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	_ = engine.node_ref(operands[0]) or_return

	if node.flags == engine.VERIFY_DYNAMIC_SCHEMA {
		if node.count != 2 {
			return .Invalid_Operand
		}
		definition := engine.node_ref(operands[1]) or_return
		if types[definition].kind != .Dictionary && types[definition].kind != .Any {
			return .Type_Error
		}
		types[index] = {kind = .Any}
		return .None
	}
	if node.flags != 0 {
		return .Invalid_Operand
	}

	type, next := engine.typecheck_flat_spec(program, operands, 1) or_return
	if next != len(operands) {
		return .Invalid_Operand
	}
	types[index] = type
	return .None
}

resolve_value_verify :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	operands := engine.operands(running_engine, node) or_return
	value := engine.resolve_operand(running_engine, operands[0]) or_return

	matched: bool
	if node.flags == engine.VERIFY_DYNAMIC_SCHEMA {
		definition := engine.resolve_operand(running_engine, operands[1]) or_return
		matched = engine.check_dynamic_schema(running_engine, definition, value, "$")
	} else {
		_, matched = engine.check_flat_spec(running_engine, operands, 1, value, "$")
	}
	if !matched {
		return nil, .Verification_Failed
	}
	return value, .None
}

verify_value_verify :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	// The spec walk this task just performed IS the output check; there is
	// no single declared kind to re-check against.
	return engine.verify_output(result, .Any)
}

// --- the authored schema, read at author time ---

// The plain value an authored literal subtree denotes, or ok = false when
// any node in it is not one of the six literal value tasks. This is the
// whole of the static/dynamic decision: a schema that reads as a value here
// compiles away; anything else keeps a schema node.
@(private = "file")
literal_value_of :: proc(authored: json.Value) -> (value: engine.Value, ok: bool) {
	object, is_object := authored.(json.Object)
	if !is_object {
		return nil, false
	}
	name, is_text := object["type"].(json.String)
	if !is_text {
		return nil, false
	}

	switch string(name) {
	case "value.null":
		return nil, true

	case "value.toggle":
		toggle, is_toggle := object["value"].(json.Boolean)
		return bool(toggle), is_toggle

	case "value.number":
		#partial switch number in object["value"] {
		case json.Float:
			return f64(number), true
		case json.Integer:
			return f64(number), true
		}
		return nil, false

	case "value.text":
		text, text_is_text := object["value"].(json.String)
		return string(text), text_is_text

	case "value.list":
		array, is_array := object["items"].(json.Array)
		if !is_array {
			return nil, false
		}
		elements := make([]engine.Value, len(array), context.temp_allocator)
		for element, position in array {
			literal, element_is_literal := literal_value_of(element)
			if !element_is_literal {
				return nil, false
			}
			elements[position] = literal
		}
		return elements, true

	case "value.dictionary":
		authored_entries, is_dictionary := object["entries"].(json.Object)
		if !is_dictionary {
			return nil, false
		}
		entries := make(map[string]engine.Value, allocator = context.temp_allocator)
		for entry_name, entry in authored_entries {
			literal, entry_is_literal := literal_value_of(entry)
			if !entry_is_literal {
				return nil, false
			}
			entries[entry_name] = literal
		}
		return entries, true
	}
	return nil, false
}

// Appends one spec node — header word, name word, then its children in
// preorder — for a schema value the caller has already established is a
// valid schema. Dictionary properties go in sorted name order, which is
// the order both check paths walk.
@(private = "file")
append_spec_words :: proc(builder: ^schema.Builder, words: ^[dynamic]u32, definition: engine.Value, name: string, required: bool) {
	entries := definition.(map[string]engine.Value)
	kind, _ := engine.schema_kind_of(entries)
	properties, _ := engine.schema_properties(entries)
	required_names, _ := engine.schema_required(entries)
	items, declares_items := entries["items"]

	child_count := u32(0)
	#partial switch kind {
	case .Dictionary:
		child_count = u32(len(properties))
	case .List:
		child_count = declares_items ? 1 : 0
	}

	append(words, engine.spec_header(kind, required, child_count), engine.text_operand(schema.intern(builder, name)))

	#partial switch kind {
	case .Dictionary:
		property_names := make([dynamic]string, 0, len(properties), context.temp_allocator)
		for property_name in properties {
			append(&property_names, property_name)
		}
		slice.sort(property_names[:])
		for property_name in property_names {
			append_spec_words(builder, words, properties[property_name], property_name, slice.contains(required_names, property_name))
		}
	case .List:
		if declares_items {
			append_spec_words(builder, words, items, "", false)
		}
	}
}
