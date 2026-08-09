package machine

// The runtime component catalog: for every Kind, its load-time typing rule
// (typecheck), its resolution rule (resolve), and its output-verification
// rule (verify). The components package defines every component — one file
// each, grouped by domain — and registers this catalog at program start
// (components/catalog.odin, which also explains how to add a component).
//
// Anything that imports the components package — the compiler does, so the
// CLI and tests get it transitively — is registered before main runs. A
// program that links the machine without the components package stays safe:
// typecheck and resolve treat an unregistered kind as invalid, so nothing
// loads and nothing runs.

Component_Runtime :: struct {
	// typecheck checks the node's structural invariants at load time and
	// records the component's output type in types[index]. Children precede
	// parents, so every child's type is already known.
	typecheck: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error,
	// resolve runs the component and produces its Value.
	resolve:   proc(machine: ^Machine, node: Node) -> (result: Value, error: Run_Error),
	// verify checks the value resolve actually produced against the output
	// the component declares. The machine runs it after every resolution.
	verify:    proc(machine: ^Machine, node: Node, result: Value) -> Run_Error,
	// pure marks a component the collapse pass may pre-calculate at compile
	// time: same inputs, same output, no host, no context.
	pure:      bool,
}

catalog: [Kind]Component_Runtime
