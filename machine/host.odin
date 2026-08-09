package machine

// Host supplies every impure capability a program may touch. The machine
// validates a component's inputs before calling into the host and verifies
// the host's answer afterward. New impure components (http, db, ...) get a
// proc here rather than doing I/O themselves — which is also what makes them
// trivially mockable in tests.

import "core:log"
import "core:math/rand"

Host :: struct {
	user:    rawptr,
	log:     proc(user: rawptr, level: Log_Level, message: string) -> bool,
	random:  proc(user: rawptr, min, max: f64) -> (f64, bool),
	// Transport only: perform the HTTP exchange and answer with the raw
	// response. The machine builds the request value, checks it, and shapes
	// the response; parsing bodies is the author's job (json_parse). Results
	// are allocated in context.temp_allocator. default_host leaves this nil —
	// Odin core has no TLS — so programs that reach the network need a
	// capable host (the CLI supplies one backed by curl).
	request: proc(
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
	),
}

default_host :: proc() -> Host {
	return {
		log = proc(user: rawptr, level: Log_Level, message: string) -> bool {
			switch level {
			case .Debug:
				log.debug(message)
			case .Info:
				log.info(message)
			case .Warning:
				log.warn(message)
			case .Error:
				log.error(message)
			}
			return true
		},
		random = proc(user: rawptr, min, max: f64) -> (f64, bool) {
			return rand.float64_range(min, max), true
		},
	}
}
