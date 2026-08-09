package http

// request_delete — url: text component, headers?: dictionary component —
// sends a DELETE request and outputs the Response value. A composite: it
// compiles to request_send(request_create(DELETE, url, headers)).

import "core:encoding/json"

import "../../schema"

schema_http_request_delete := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "request_delete",
	description = "Sends a DELETE request to a URL and outputs the response value.",
	input       = {
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .Text}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Dictionary}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_request_delete,
	compile     = compile_http_request_delete,
}

validate_http_request_delete :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_http_request_delete)
	return {type = {kind = .Any}}
}

compile_http_request_delete :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	return emit_request_method(builder, object, "DELETE")
}
