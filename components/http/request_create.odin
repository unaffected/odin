package http

// request_create — method: choice, url: string component, headers?: object
// component, body?: string component — builds a Request-shaped object
// value WITHOUT sending it (middleware builds and inspects messages too).
//
// This is a COMPOSITE component: it has no Kind and no runtime. Its
// compile proc emits an expansion of primitives — here a plain object
// literal — so the machine, the typechecker, and the binary format never
// learn it exists. Sugar is free at run time, and the collapse pass folds
// a static request into a single literal.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_http_request_create := blueprint.Specification {
	id          = .Invalid, // composite: compiles away
	name        = "request_create",
	description = "Builds an HTTP request value: method, url, headers, body.",
	input       = {
		{name = "method", description = "The HTTP method.", shape = .Choice, choices = {"GET", "POST", "PUT", "PATCH", "DELETE"}},
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .String}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Object}, requirement = .Optional},
		{name = "body", description = "The request body, already encoded as text (json_print).", shape = .Component, produces = {kind = .String}, requirement = .Optional},
	},
	output      = {kind = .Object},
	validate    = validate_http_request_create,
	compile     = compile_http_request_create,
}

validate_http_request_create :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_request_create)
	return {type = request_object_type()}
}

compile_http_request_create :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	return emit_request_object(builder, object, blueprint.string_of(object, "method"))
}

// The static output type every request-building composite shares.
request_object_type :: proc() -> machine.Type {
	properties := make([]machine.Property, 4, context.temp_allocator)
	properties[0] = {name = "body", type = {kind = .Any}}
	properties[1] = {name = "headers", type = {kind = .Object}}
	properties[2] = {name = "method", type = {kind = .String}}
	properties[3] = {name = "url", type = {kind = .String}}
	return {kind = .Object, properties = properties}
}

// Emits the Request-shaped object literal every request composite shares:
// method as a string node, url from the blueprint, headers defaulting to
// an empty object, body defaulting to null. Entries land in the child pool
// in sorted key order (body, headers, method, url), matching
// emit_map_field's determinism rule.
emit_request_object :: proc(builder: ^blueprint.Builder, object: json.Object, method: string) -> u32 {
	method_index := blueprint.push(builder, {kind = .String, a = blueprint.intern(builder, method)})
	url := blueprint.emit_field(builder, object, "url")
	headers := blueprint.emit_optional_field(builder, object, "headers")
	if headers == machine.NIL_INDEX {
		headers = blueprint.push(builder, {kind = .Object, a = u32(len(builder.children)), b = 0})
	}
	body := blueprint.emit_optional_field(builder, object, "body")
	if body == machine.NIL_INDEX {
		body = blueprint.push(builder, {kind = .Null})
	}
	offset := u32(len(builder.children))
	append(
		&builder.children,
		blueprint.intern(builder, "body"),
		body,
		blueprint.intern(builder, "headers"),
		headers,
		blueprint.intern(builder, "method"),
		method_index,
		blueprint.intern(builder, "url"),
		url,
	)
	return blueprint.push(builder, {kind = .Object, a = offset, b = 4})
}

// Emits the whole send: the request object above wrapped in a
// Request_Send node. The five method composites compile through this.
emit_request_method :: proc(builder: ^blueprint.Builder, object: json.Object, method: string) -> u32 {
	request := emit_request_object(builder, object, method)
	return blueprint.push(builder, {kind = .Request_Send, a = request})
}
