package engine

// The runtime task catalog: for every Kind, its load-time typing rule
// (typecheck), its resolution rule (resolve), and its output-verification
// rule (verify). The tasks package defines every task — one file
// each, grouped by domain — and registers this catalog at program start
// (tasks/catalog.odin, which also explains how to add a task).
//
// Anything that imports the tasks package — the compiler does, so the
// CLI and tests get it transitively — is registered before main runs. A
// program that links the engine without the tasks package stays safe:
// typecheck and resolve treat an unregistered kind as invalid, so nothing
// loads and nothing runs.

Runtime :: struct {
	// typecheck checks the node's structural invariants at load time and
	// records the task's output type in types[index]. Children precede
	// parents, so every child's type is already known.
	typecheck: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error,
	// resolve runs the task and produces its Value.
	resolve:   proc(engine: ^Engine, node: Node) -> (result: Value, error: Run_Error),
	// verify checks the value resolve actually produced against the output
	// the task declares. The engine runs it after every resolution.
	verify:    proc(engine: ^Engine, node: Node, result: Value) -> Run_Error,
	// pure marks a task the collapse pass may pre-calculate at compile
	// time: same inputs, same output, no host, no context.
	pure:      bool,
}

catalog: [Kind]Runtime
