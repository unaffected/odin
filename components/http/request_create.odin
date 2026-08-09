package http

// request_create — method: choice, url: text component, headers?: object
// component, body?: text component — builds a Request-shaped object
// value WITHOUT sending it (middleware builds and inspects messages too).
//
// This is a COMPOSITE component: it has no Kind and no runtime. Its
// compile proc emits an expansion of primitives — here a plain object
// literal — so the engine, the typechecker, and the binary format never
// learn it exists. Sugar is free at run time, and the collapse pass folds
// a static request into a single value.

import "core:encoding/json"

import "../../schema"
import "../../engine"

schema_http_request_create := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "request_create",
	description = "Builds an HTTP request value: method, url, headers, body.",
	input       = {
		{name = "method", description = "The HTTP method.", shape = .Choice, choices = {"GET", "POST", "PUT", "PATCH", "DELETE"}},
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .Text}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Dictionary}, requirement = .Optional},
		{name = "body", description = "The request body, already encoded as text (json_print).", shape = .Component, produces = {kind = .Text}, requirement = .Optional},
	},
	output      = {kind = .Dictionary},
	validate    = validate_http_request_create,
	compile     = compile_http_request_create,
}

validate_http_request_create :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_create)
	return {type = request_object_type()}
}

compile_http_request_create :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return emit_request_object(builder, object, schema.text_of(object, "method"))
}

// The static output type every request-building composite shares.
request_object_type :: proc() -> engine.Type {
	properties := make([]engine.Property, 4, context.temp_allocator)
	properties[0] = {name = "body", type = {kind = .Any}}
	properties[1] = {name = "headers", type = {kind = .Dictionary}}
	properties[2] = {name = "method", type = {kind = .Text}}
	properties[3] = {name = "url", type = {kind = .Text}}
	return {kind = .Dictionary, properties = properties}
}

// Emits the Request-shaped dictionary literal every request composite
// shares: method as a text node, url from the schema, headers defaulting
// to an empty dictionary, body defaulting to null. Entries land in sorted
// key order (body, headers, method, url), matching map_field's
// determinism rule.
emit_request_object :: proc(builder: ^schema.Builder, object: json.Object, method: string) -> u32 {
	method_index := schema.push(builder, .Text, engine.text_operand(schema.intern(builder, method)))
	url := schema.field(builder, object, "url")
	headers, has_headers := schema.optional_field(builder, object, "headers")
	if !has_headers {
		headers = schema.push(builder, .Dictionary)
	}
	body, has_body := schema.optional_field(builder, object, "body")
	if !has_body {
		body = schema.push(builder, .Null)
	}
	return schema.push(
		builder,
		.Dictionary,
		engine.text_operand(schema.intern(builder, "body")),
		engine.node_operand(body),
		engine.text_operand(schema.intern(builder, "headers")),
		engine.node_operand(headers),
		engine.text_operand(schema.intern(builder, "method")),
		engine.node_operand(method_index),
		engine.text_operand(schema.intern(builder, "url")),
		engine.node_operand(url),
	)
}

// Emits the whole send: the request object above wrapped in a
// Request_Send node. The five method composites compile through this.
emit_request_method :: proc(builder: ^schema.Builder, object: json.Object, method: string) -> u32 {
	request := emit_request_object(builder, object, method)
	return schema.push(builder, .Request_Send, engine.node_operand(request))
}
