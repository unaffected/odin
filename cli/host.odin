package main

// The CLI's host: everything default_host offers, plus real HTTP through
// curl — Odin core has no TLS, and curl is everywhere the CLI is. curl -s
// -i -L captures every header block and the body; on redirects the LAST
// header block describes the body, so parsing keeps the final one.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import "../machine"

cli_host :: proc() -> machine.Host {
	host := machine.default_host()
	host.request = curl_request
	return host
}

curl_request :: proc(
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
	command := make([dynamic]string, context.temp_allocator)
	append(&command, "curl", "--silent", "--include", "--location", "--request", method, url)
	for name, value in headers {
		append(&command, "--header", fmt.tprintf("%s: %s", name, value))
	}
	if body != "" {
		append(&command, "--data-binary", body)
	}

	state, stdout, _, exec_error := os.process_exec({command = command[:]}, context.temp_allocator)
	if exec_error != nil || !state.exited || state.exit_code != 0 {
		return 0, nil, "", false
	}
	return parse_http_transcript(string(stdout))
}

// Splits curl --include output into the final status line + headers and
// the body. Redirects and 100-continue responses stack several header
// blocks; only the last one describes the body.
parse_http_transcript :: proc(transcript: string) -> (status: int, response_headers: map[string]string, response_body: string, ok: bool) {
	rest := transcript
	block := ""
	for strings.has_prefix(rest, "HTTP/") {
		separator := strings.index(rest, "\r\n\r\n")
		if separator < 0 {
			return 0, nil, "", false
		}
		block = rest[:separator]
		rest = rest[separator + len("\r\n\r\n"):]
	}
	if block == "" {
		return 0, nil, "", false
	}

	lines := strings.split(block, "\r\n", context.temp_allocator)
	status_words := strings.split(lines[0], " ", context.temp_allocator)
	if len(status_words) < 2 {
		return 0, nil, "", false
	}
	parsed_status, status_ok := strconv.parse_int(status_words[1])
	if !status_ok {
		return 0, nil, "", false
	}

	response_headers = make(map[string]string, allocator = context.temp_allocator)
	for line in lines[1:] {
		colon := strings.index(line, ":")
		if colon < 0 {
			continue
		}
		name := strings.trim_space(line[:colon])
		value := strings.trim_space(line[colon + 1:])
		response_headers[name] = value
	}
	return parsed_status, response_headers, rest, true
}
