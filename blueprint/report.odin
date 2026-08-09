package blueprint

// A Report is the message bag for one compilation: every problem found in a
// blueprint, each carrying the JSON path that caused it. Validation never
// stops at the first problem — the report collects them all, in document
// order, so an author fixes a blueprint in one round trip.

import "base:runtime"

Problem :: struct {
	path:    string, // `$.steps[1].condition`
	message: string, // one complete sentence, written in messages.odin
}

Report :: struct {
	allocator: runtime.Allocator,
	problems:  [dynamic]Problem,
}

make_report :: proc(allocator := context.allocator) -> Report {
	return {allocator = allocator, problems = make([dynamic]Problem, allocator)}
}

is_clean :: proc(report: Report) -> bool {
	return len(report.problems) == 0
}

destroy_report :: proc(report: ^Report) {
	for problem in report.problems {
		delete(problem.path, report.allocator)
		delete(problem.message, report.allocator)
	}
	delete(report.problems)
	report^ = {}
}
