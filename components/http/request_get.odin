package http

// request_get — url: string component, headers?: object component — sends a
// GET request and outputs the Response value. A composite: it compiles to
// request_send(request_create(GET, url, headers)) and does not exist at
// run time.

import "core:encoding/json"

import "../../blueprint"

specification_http_request_get := blueprint.Specification {
	id          = .Invalid, // composite: compiles away
	name        = "request_get",
	description = "Sends a GET request to a URL and outputs the response value.",
	input       = {
		{name = "url", description = "The URL to request.", shape = .Component, produces = {kind = .String}},
		{name = "headers", description = "The request headers; values must be strings.", shape = .Component, produces = {kind = .Object}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_request_get,
	compile     = compile_http_request_get,
}

validate_http_request_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_request_get)
	return {type = {kind = .Any}}
}

compile_http_request_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	return emit_request_method(builder, object, "GET")
}
