package text

// ip_v6 / ip — IP-address shape checks that a single text.matches alias
// can't express. IPv6's full and compressed forms don't collapse into one
// regex (the compressed form's "::" can stand for any run-length of
// elided groups), so ip_v6 is a composite: logic.some over one pattern
// per form. ip adds an author-time version choice ("4", "6", or "any",
// default "any") and compiles to exactly the check(s) that version calls
// for — never all three unconditionally — so an authored "version": "4"
// never even builds an IPv6 node.
//
// Both are composites: id = .Invalid, compile-only, no runtime kind of
// their own.

import "core:encoding/json"

import "../../schema"
import "../../engine"

IP_V4_PATTERN :: `^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$`
IP_V6_FULL_PATTERN :: `^([0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}$`
IP_V6_COMPRESSED_PATTERN :: `^(([0-9a-fA-F]{1,4}:)*[0-9a-fA-F]{1,4})?::(([0-9a-fA-F]{1,4}:)*[0-9a-fA-F]{1,4})?$`

schema_text_ip_v6 := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.ip_v6",
	description = "Whether the text is a valid IPv6 address, full or compressed form.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_ip_v6,
	compile     = compile_text_ip_v6,
}

validate_text_ip_v6 :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_ip_v6)
	return {type = {kind = .Toggle}}
}

compile_text_ip_v6 :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	return push_ip_v6_check(builder, value)
}

// Shared by text.ip_v6 and text.ip's "6"/"any" branches: value is an
// already-emitted node index (see number.sign's doc comment on reusing a
// node ref rather than re-authoring the same fragment).
@(private = "file")
push_ip_v6_check :: proc(builder: ^schema.Builder, value: u32) -> u32 {
	full := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IP_V6_FULL_PATTERN)))
	compressed := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IP_V6_COMPRESSED_PATTERN)))
	return schema.push(builder, .Some, engine.node_operand(full), engine.node_operand(compressed))
}

schema_text_ip := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.ip",
	description = "Whether the text is a valid IP address of the given version (default \"any\").",
	input       = {
		{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}},
		{
			name = "version",
			description = "Which IP version to accept: \"4\", \"6\", or \"any\".",
			shape = .Choice,
			choices = {"4", "6", "any"},
			requirement = .Optional,
		},
	},
	output      = {kind = .Toggle},
	validate    = validate_text_ip,
	compile     = compile_text_ip,
}

validate_text_ip :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_ip)
	return {type = {kind = .Toggle}}
}

@(private = "file")
ip_version_choice :: proc(object: json.Object) -> string {
	if _, present := object["version"]; present {
		return schema.text_of(object, "version")
	}
	return "any"
}

compile_text_ip :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value") // emitted once
	switch ip_version_choice(object) {
	case "6":
		return push_ip_v6_check(builder, value)
	case "4":
		return schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IP_V4_PATTERN)))
	case:
		v4 := schema.push(builder, .Matches, engine.node_operand(value), engine.text_operand(schema.intern(builder, IP_V4_PATTERN)))
		v6 := push_ip_v6_check(builder, value)
		return schema.push(builder, .Some, engine.node_operand(v4), engine.node_operand(v6))
	}
}
