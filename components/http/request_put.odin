package http

// request_put — url: string component, body: string component, headers?:
// object component — sends a PUT request and outputs the Response value.
// A composite: it compiles to request_send(request_create(PUT, url,
// headers, body)).

import "core:encoding/json"

import "../../schema"

schema_http_request_put := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "request_put",
	description = "Sends a PUT request with a body and outputs the response value.",
	input       = {
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .String}},
		{name = "body", description = "The request body, already encoded as text (json_print).", shape = .Component, produces = {kind = .String}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Object}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_request_put,
	compile     = compile_http_request_put,
}

validate_http_request_put :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_put)
	return {type = {kind = .Any}}
}

compile_http_request_put :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return emit_request_method(builder, object, "PUT")
}
