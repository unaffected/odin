package machine

// Host supplies every impure capability a program may touch. The machine
// validates a component's inputs before calling into the host and verifies
// the host's answer afterward. New impure components (http, db, ...) get a
// proc here rather than doing I/O themselves — which is also what makes them
// trivially mockable in tests.

import "core:log"
import "core:math/rand"

Host :: struct {
	user:   rawptr,
	log:    proc(user: rawptr, level: Log_Level, message: string) -> bool,
	random: proc(user: rawptr, min, max: f64) -> (f64, bool),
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
