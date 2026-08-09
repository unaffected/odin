package compiler

// The HTTP primitives against a recording mock host. Same full-pipeline
// discipline as the other suites: compile -> encode -> load -> run.

import "core:strings"
import "core:testing"

import "../machine"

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
	host: machine.Host,
	location := #caller_location,
) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	testing.expectf(test, ok, "compile failed: %v", report.problems, loc = location)
	destroy_report(&report)
	if !ok {
		return nil, .None
	}
	defer machine.destroy(&program)

	binary := machine.encode(program)
	defer delete(binary)

	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None, loc = location)
	if load_error != .None {
		return nil, .None
	}
	defer machine.destroy(&loaded)

	value, run_error = machine.run(&loaded, host)
	value = machine.clone_value(value, context.temp_allocator)
	return
}

@(private = "file")
REQUEST_OBJECT :: `{"type": "object", "entries": {
	"method": {"type": "string", "value": "GET"},
	"url": {"type": "string", "value": "https://example.test/events"},
	"headers": {"type": "object", "entries": {"accept": {"type": "string", "value": "application/json"}}},
	"body": {"type": "null"}}}`

@(test)
request_send_calls_the_host_and_shapes_the_response :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := machine.Host {
		user    = &recording,
		request = record_request,
	}
	value, run_error := run_with_host(test, `{"type": "request_send", "request": ` + REQUEST_OBJECT + `}`, host)
	testing.expect_value(test, run_error, machine.Run_Error.None)

	response := value.(map[string]machine.Value)
	testing.expect_value(test, response["status"].(f64), 200)
	testing.expect_value(test, response["body"].(string), `[{"type": "PushEvent"}]`)
	testing.expect_value(test, recording.method, "GET")
	testing.expect_value(test, recording.url, "https://example.test/events")
	testing.expect_value(test, recording.accept, "application/json")
}

@(test)
request_send_without_a_capable_host_fails_cleanly :: proc(test: ^testing.T) {
	_, run_error := run_with_host(test, `{"type": "request_send", "request": ` + REQUEST_OBJECT + `}`, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.Effect_Failed)
}

@(test)
header_get_matches_case_insensitively :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := machine.Host {
		user    = &recording,
		request = record_request,
	}
	value, run_error := run_with_host(test, `{
		"type": "header_get",
		"message": {"type": "request_send", "request": ` + REQUEST_OBJECT + `},
		"name": {"type": "string", "value": "content-type"}}`, host)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "application/json")
}

@(test)
header_set_normalizes_and_replaces :: proc(test: ^testing.T) {
	value, run_error := run_with_host(test, `{
		"type": "header_get",
		"message": {"type": "header_set",
			"message": ` + REQUEST_OBJECT + `,
			"name": {"type": "string", "value": "Accept"},
			"value": {"type": "string", "value": "text/html"}},
		"name": {"type": "string", "value": "ACCEPT"}}`, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "text/html")
}

// --- composites: request_create and the method helpers ---

@(test)
request_get_compiles_to_request_send_over_an_object :: proc(test: ^testing.T) {
	// The composite must expand to primitives only: its root is a
	// Request_Send node over an Object literal, and no trace of the
	// composite exists in the binary.
	source := `{
		"type": "request_get",
		"url": {"type": "string", "value": "https://example.test/"}}`
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expectf(test, ok, "compile failed: %v", report.problems)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	root := program.nodes[program.root]
	testing.expect_value(test, root.kind, machine.Kind.Request_Send)
	request := program.nodes[root.a]
	testing.expect_value(test, request.kind, machine.Kind.Object)
	testing.expect_value(test, request.b, u32(4))
}

@(test)
request_post_sends_method_and_body :: proc(test: ^testing.T) {
	recording: Recorded_Request
	host := machine.Host {
		user    = &recording,
		request = record_request,
	}
	_, run_error := run_with_host(test, `{
		"type": "request_post",
		"url": {"type": "string", "value": "https://example.test/items"},
		"body": {"type": "json_print", "value": {"type": "object", "entries": {"name": {"type": "string", "value": "odin"}}}}}`, host)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, recording.method, "POST")
	testing.expect_value(test, recording.body, `{"name":"odin"}`)
}

@(test)
request_create_builds_without_sending :: proc(test: ^testing.T) {
	value, run_error := run_with_host(test, `{
		"type": "get",
		"value": {"type": "request_create",
			"method": "PUT",
			"url": {"type": "string", "value": "https://example.test/items/1"}},
		"path": {"type": "string", "value": "method"}}`, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "PUT")
}

@(test)
request_get_rejects_a_missing_url :: proc(test: ^testing.T) {
	source := `{"type": "request_get"}`
	_, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, !ok, "a request_get without url must fail validation")
}
