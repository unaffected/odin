package http

// request_post — url: text component, body: text component, headers?:
// dictionary component — sends a POST request and outputs the Response value.
// A composite: it compiles to request_send(request_create(POST, url,
// headers, body)). The body is already-encoded text — pair with json_print.

import "core:encoding/json"

import "../../schema"

schema_http_request_post := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "request_post",
	description = "Sends a POST request with a body and outputs the response value.",
	input       = {
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .Text}},
		{name = "body", description = "The request body, already encoded as text (json_print).", shape = .Component, produces = {kind = .Text}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Dictionary}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_request_post,
	compile     = compile_http_request_post,
}

validate_http_request_post :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_post)
	return {type = {kind = .Any}}
}

compile_http_request_post :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return emit_request_method(builder, object, "POST")
}
