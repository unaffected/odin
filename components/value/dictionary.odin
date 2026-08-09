package value

// dictionary — entries: {name: component, ...} — a literal dictionary. Every entry
// value is itself a component; a plain JSON object is just the case where
// every entry is a value. Its operands are (text ref key, node ref child)
// per entry, in sorted key order. The dictionary's type carries the name
// and output type of every entry.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_value_dictionary := schema.Schema {
	id          = .Dictionary,
	name        = "dictionary",
	description = "A literal dictionary; each entry's value is a component.",
	input       = {{name = "entries", description = "The name-to-component entries whose outputs become the properties.", shape = .Component_Map, produces = {kind = .Any}}},
	output      = {kind = .Dictionary},
	validate    = validate_value_dictionary,
	compile     = compile_value_dictionary,
	typecheck   = typecheck_value_dictionary,
	resolve     = resolve_value_dictionary,
	verify      = verify_value_dictionary,
	pure        = true,
}

validate_value_dictionary :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	checked := schema.validate_fields(report, object, path, schema_value_dictionary)
	entries := checked[0]
	if !entries.present || entries.produced.poisoned {
		return schema.POISONED
	}
	properties := make([]engine.Property, len(entries.entries), context.temp_allocator)
	for entry, position in entries.entries {
		type := entry.produced.poisoned ? engine.Type{kind = .Any} : entry.produced.type
		properties[position] = {name = entry.name, type = type}
	}
	return {type = {kind = .Dictionary, properties = properties}}
}

compile_value_dictionary :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return schema.push(builder, schema_value_dictionary.id, ..schema.map_field(builder, object, "entries"))
}

typecheck_value_dictionary :: proc(program: engine.Program, node: engine.Node, index: u32, types: []engine.Type) -> engine.Load_Error {
	if node.count % 2 != 0 {
		return .Invalid_Operand
	}
	operands := engine.operands_of(program, node)
	entry_count := int(node.count) / 2
	properties := make([]engine.Property, entry_count, context.temp_allocator)
	for position in 0 ..< entry_count {
		name_index := engine.text_ref(operands[2 * position]) or_return
		child := engine.node_ref(operands[2 * position + 1]) or_return
		properties[position] = {name = program.strings[name_index], type = types[child]}
	}
	types[index] = {kind = .Dictionary, properties = properties}
	return .None
}

resolve_value_dictionary :: proc(running_engine: ^engine.Engine, node: engine.Node) -> (result: engine.Value, error: engine.Run_Error) {
	pairs := engine.operands(running_engine, node) or_return
	entries := make(map[string]engine.Value, allocator = context.temp_allocator)
	for position := 0; position + 1 < len(pairs); position += 2 {
		name := engine.operand_text(running_engine, pairs[position]) or_return
		entries[name] = engine.resolve_operand(running_engine, pairs[position + 1]) or_return
	}
	return entries, .None
}

verify_value_dictionary :: proc(running_engine: ^engine.Engine, node: engine.Node, result: engine.Value) -> engine.Run_Error {
	entries, is_dictionary := result.(map[string]engine.Value)
	if !is_dictionary {
		return .Invalid_Output
	}
	if len(entries) != int(node.count) / 2 {
		return .Invalid_Output
	}
	return .None
}
