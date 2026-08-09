package compiler

// The end-to-end workflow the context/http/codec/collection work exists
// for: seed scores and a username, build the request URL with replace,
// fetch events, parse the body, and reduce event types into one score.
// The blueprint under test is the shipped example, embedded at compile
// time so the test and the example can never drift.

import "core:strings"
import "core:testing"

import "../machine"

@(private = "file")
GITHUB_SCORE_BLUEPRINT := #load("../examples/github-score.json", string)

// Two pushes (1+1), a pull request (5), a fork (2), and an unknown event
// type (0): 9.
@(private = "file")
FIXTURE_EVENTS :: `[
	{"type": "PushEvent", "id": "1"},
	{"type": "PushEvent", "id": "2"},
	{"type": "PullRequestEvent", "id": "3"},
	{"type": "ForkEvent", "id": "4"},
	{"type": "MysteryEvent", "id": "5"}
]`

@(private = "file")
Fixture_Server :: struct {
	requested_url: string,
}

@(private = "file")
serve_fixture_events :: proc(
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
	server := (^Fixture_Server)(user)
	server.requested_url = strings.clone(url, context.temp_allocator)
	response_headers = make(map[string]string, allocator = context.temp_allocator)
	response_headers["Content-Type"] = "application/json"
	return 200, response_headers, FIXTURE_EVENTS, true
}

@(test)
github_event_score_workflow_end_to_end :: proc(test: ^testing.T) {
	program, report, ok := compile(transmute([]byte)GITHUB_SCORE_BLUEPRINT)
	testing.expectf(test, ok, "compile failed: %v", report.problems)
	destroy_report(&report)
	if !ok {
		return
	}
	defer machine.destroy(&program)

	binary := machine.encode(program)
	defer delete(binary)
	loaded, load_error := machine.load(binary)
	testing.expect_value(test, load_error, machine.Load_Error.None)
	defer machine.destroy(&loaded)

	server: Fixture_Server
	host := machine.Host {
		user    = &server,
		request = serve_fixture_events,
	}
	value, run_error := machine.run(&loaded, host)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 9)
	testing.expect_value(test, server.requested_url, "https://api.github.com/users/cklmercer/events")
}
