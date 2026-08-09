package schema

// Where a compiled node came from: the task name the author actually wrote
// (an alias keeps its alias name) and the authored document path. A side
// artifact of the authoring build — never encoded into the serving binary.
Provenance :: struct {
	task: string,
	path: string,
}
