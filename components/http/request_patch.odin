package http

// request_patch — url: text component, body: text component, headers?:
// dictionary component — sends a PATCH request and outputs the Response value.
// A composite: it compiles to request_send(request_create(PATCH, url,
// headers, body)).

import "core:encoding/json"

import "../../schema"

schema_http_request_patch := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "request_patch",
	description = "Sends a PATCH request with a body and outputs the response value.",
	input       = {
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .Text}},
		{name = "body", description = "The request body, already encoded as text (json_print).", shape = .Component, produces = {kind = .Text}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Dictionary}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_request_patch,
	compile     = compile_http_request_patch,
}

validate_http_request_patch :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_patch)
	return {type = {kind = .Any}}
}

compile_http_request_patch :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return emit_request_method(builder, object, "PATCH")
}
