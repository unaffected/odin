package tests

// The HTTP primitives against a recording mock host. Same full-pipeline
// discipline as the other suites: compile -> encode -> load -> run.

import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

@(private = "file")
Recorded_Request :: struct {
	method: string,
	url:    string,
	accept: string,
	body:   string,
}

@(private = "file")
record_request :: proc(
	user: rawptr,
	method: string,
	url: string,
	headers: map[string]string,
	body: string,
) -> (
	status: int,
	response_headers: map[string]string,
	response_body: string,
	ok: bool,
) {
	recorded := (^Recorded_Request)(user)
	recorded.method = strings.clone(method, context.temp_allocator)
	recorded.url = strings.clone(url, context.temp_allocator)
	for name, value in headers {
		if name == "accept" {
			recorded.accept = strings.clone(value, context.temp_allocator)
		}
	}
	recorded.body = strings.clone(body, context.temp_allocator)

	response_headers = make(map[string]string, allocator = context.temp_allocator)
	response_headers["Content-Type"] = "application/json"
	return 200, response_headers, `[{"type": "PushEvent"}]`, true
}

@(private = "file")
run_with_host :: proc(
	test: ^testing.T,
	source: string,
	host: engine.Host,
	location := #caller_location,
) -> (value: engine.Value, run_error: engine.Run_Error) {
	program, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer engine.destroy(&program)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None, loc = location)
	if load_error != .None {
		delete(binary)
		return nil, .None
	}
	defer engine.destroy(&loaded)

	value, run_error = engine.run(&loaded, host)
	value = engine.clone_value(value, context.temp_allocator)
	return
}

@(private = "file")
REQUEST_OBJECT :: `{"type": "value.dictionary", "entries": {
	"method": {"type": "value.text", "value": "GET"},
	"url": {"type": "value.text", "value": "https://example.test/events"},
	"headers": {"type": "value.dictionary", "entries": {"accept": {"type": "value.text", "value": "application/json"}}},
	"body": {"type": "value.null"}}}`

@(test)
request_send_calls_the_host_and_shapes_the_response :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := engine.Host {
		user    = &recording,
		request = record_request,
	}
	value, run_error := run_with_host(test, `{"type": "request.send", "request": ` + REQUEST_OBJECT + `}`, host)
	testing.expect_value(test, run_error, engine.Run_Error.None)

	response := value.(map[string]engine.Value)
	testing.expect_value(test, response["status"].(f64), 200)
	testing.expect_value(test, response["body"].(string), `[{"type": "PushEvent"}]`)
	testing.expect_value(test, recording.method, "GET")
	testing.expect_value(test, recording.url, "https://example.test/events")
	testing.expect_value(test, recording.accept, "application/json")
}

@(test)
request_send_without_a_capable_host_fails_cleanly :: proc(test: ^testing.T) {
	_, run_error := run_with_host(test, `{"type": "request.send", "request": ` + REQUEST_OBJECT + `}`, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.Missing_Capability)
}

@(test)
header_get_matches_case_insensitively :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := engine.Host {
		user    = &recording,
		request = record_request,
	}
	value, run_error := run_with_host(test, `{
		"type": "request.header_get",
		"message": {"type": "request.send", "request": ` + REQUEST_OBJECT + `},
		"name": {"type": "value.text", "value": "content-type"}}`, host)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "application/json")
}

@(test)
header_set_normalizes_and_replaces :: proc(test: ^testing.T) {
	value, run_error := run_with_host(test, `{
		"type": "request.header_get",
		"message": {"type": "request.header_set",
			"message": ` + REQUEST_OBJECT + `,
			"name": {"type": "value.text", "value": "Accept"},
			"value": {"type": "value.text", "value": "text/html"}},
		"name": {"type": "value.text", "value": "ACCEPT"}}`, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "text/html")
}

// --- composites: request_create and the method helpers ---

@(test)
request_get_compiles_to_request_send_over_an_object :: proc(test: ^testing.T) {
	// The composite must expand to primitives only: its root is a
	// Request_Send node over an Object literal, and no trace of the
	// composite exists in the binary.
	source := `{
		"type": "request.get",
		"url": {"type": "value.text", "value": "https://example.test/"}}`
	program, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
	testing.expectf(test, ok, "compile failed: %v", report.problems)
	if !ok {
		return
	}
	defer engine.destroy(&program)

	root := program.nodes[program.root]
	testing.expect_value(test, root.kind, engine.Kind.Request_Send)
	request := program.nodes[engine.operand_payload(program.operands[root.first])]
	testing.expect_value(test, request.kind, engine.Kind.Dictionary)
	testing.expect_value(test, request.count, u16(8)) // four (key, child) entry pairs
}

@(test)
request_post_sends_method_and_body :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := engine.Host {
		user    = &recording,
		request = record_request,
	}
	_, run_error := run_with_host(test, `{
		"type": "request.post",
		"url": {"type": "value.text", "value": "https://example.test/items"},
		"body": {"type": "codec.json_print", "value": {"type": "value.dictionary", "entries": {"name": {"type": "value.text", "value": "odin"}}}}}`, host)
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, recording.method, "POST")
	testing.expect_value(test, recording.body, `{"name":"odin"}`)
}

// The three remaining method composites. Each expands to the same
// request_send(request_create(METHOD, ...)) shape request.get and
// request.post already prove; what these assert is that each one names its
// own method — a copy-paste slip in emit_request_method would otherwise go
// unnoticed until a host saw the wrong verb.
@(test)
request_put_patch_and_delete_send_their_own_methods :: proc(test: ^testing.T) {
	Method_Case :: struct {
		task:   string,
		method: string,
		body:   string, // the "body" field, or "" when the composite takes none
	}
	cases := []Method_Case {
		{task = "request.put", method = "PUT", body = `, "body": {"type": "value.text", "value": "replaced"}`},
		{task = "request.patch", method = "PATCH", body = `, "body": {"type": "value.text", "value": "patched"}`},
		{task = "request.delete", method = "DELETE", body = ""},
	}
	for method_case in cases {
		recording: Recorded_Request
		host := engine.Host {
			user    = &recording,
			request = record_request,
		}
		source := strings.concatenate(
			{
				`{"type": "`,
				method_case.task,
				`", "url": {"type": "value.text", "value": "https://example.test/items/1"}`,
				method_case.body,
				`}`,
			},
			context.temp_allocator,
		)
		_, run_error := run_with_host(test, source, host)
		testing.expect_value(test, run_error, engine.Run_Error.None)
		testing.expect_value(test, recording.method, method_case.method)
		testing.expect_value(test, recording.url, "https://example.test/items/1")
	}
}

@(test)
request_create_builds_without_sending :: proc(test: ^testing.T) {
	value, run_error := run_with_host(test, `{
		"type": "value.get",
		"value": {"type": "request.create",
			"method": "PUT",
			"url": {"type": "value.text", "value": "https://example.test/items/1"}},
		"path": {"type": "value.text", "value": "method"}}`, engine.Host{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(string), "PUT")
}

@(test)
request_get_rejects_a_missing_url :: proc(test: ^testing.T) {
	source := `{"type": "request.get"}`
	_, report, ok := compiler.compile(transmute([]byte)source)
	defer compiler.destroy_report(&report)
	testing.expect(test, !ok, "a request_get without url must fail validation")
}
