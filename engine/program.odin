package engine

// A Program is the compiled binary form of a schema: a flat, postorder
// table of fixed-size nodes plus a tagged operand pool, a const pool, and
// a string table. Children always appear before their parents, so every
// node-ref operand is strictly less than its parent's index: cycles are
// impossible by construction, and a single forward pass can type-check an
// entire program.

// Every task kind the engine knows how to run. A task's Kind is its
// stable identifier — the Schema carries it as `id`, and it is what
// the binary format stores for each node.
//
// To add a task, see catalog.odin.
Kind :: enum u8 {
	Invalid,
	Noop,
	Null,
	Toggle,
	Number,
	Text,
	List,
	Dictionary,
	Sum,
	Product,
	Quotient,
	Remainder,
	Equal,
	Greater,
	All,
	Some,
	None,
	Log,
	Sequence,
	Conditional,
	Random,
	Greater_Or_Equal,
	Less,
	Less_Or_Equal,
	Between,
	Between_Or_Equal,
	Is_Type,
	Positive,
	Negative,
	Integer,
	Multiple_Of,
	Contains,
	Starts_With,
	Ends_With,
	Matches,
	Length,
	Guard,
	Context_Get,
	Context_Set,
	Context_Exists,
	Context_Type,
	Reduce,
	Get,
	Replace,
	Request_Send,
	Header_Get,
	Header_Set,
	Json_Parse,
	Json_Print,
	Rule,
	Verify,
	Casing,
	Charset,
	Trimmed,
	Finite,
	Parse_Date,
	Checksum,
	Map,
	Filter,
	Each,
	Sorted,
	Unique,
	Contains_All,
	Contains_Any,
	In_Set,
	Empty,
	Service_Check,
	Dns_Resolve,
	Reachable,
	Resource_Create,
	Field_Create,
	Record_Create,
	Record_Get,
	Record_Find,
	Resource_Get,
	Resource_Find,
	Resource_Update,
	Resource_Delete,
	Field_Get,
	Field_Find,
	Field_Update,
	Field_Delete,
	Index_Create,
	Index_Delete,
	Record_Update,
	Record_Delete,
	Record_Count,
}

// True when any node runs a data task — running the program needs an App
// that carries the data capability. This is the header's Needs_Data bit
// read back, so a host asks the question in constant time; the scan that
// answers it happens once, at encode.
uses_data :: proc(program: ^Program) -> bool {
	return .Needs_Data in program.flags
}

// The scan behind the Needs_Data capability bit. encode runs it once and
// stamps the answer; load re-derives it for untrusted bytes to make sure
// the header's claim matches the nodes.
program_needs_data :: proc(program: Program) -> bool {
	for node in program.nodes {
		#partial switch node.kind {
		case .Resource_Create,
		     .Resource_Get,
		     .Resource_Find,
		     .Resource_Update,
		     .Resource_Delete,
		     .Field_Create,
		     .Field_Get,
		     .Field_Find,
		     .Field_Update,
		     .Field_Delete,
		     .Index_Create,
		     .Index_Delete,
		     .Record_Create,
		     .Record_Get,
		     .Record_Find,
		     .Record_Update,
		     .Record_Delete,
		     .Record_Count:
			return true
		}
	}
	return false
}

// One compiled task: 8 bytes. A node's operands are the contiguous
// pool slice operands[first : first + count]; what each position means is
// the task's contract (see its typecheck proc). flags selects between a
// task's node forms — the only user today is Verify, whose flags say
// whether the schema is a flat spec in the operand words or a node ref
// (see spec.odin); every other task leaves it 0.
Node :: struct {
	kind:  Kind,
	flags: u8,
	count: u16,
	first: u32,
}

// --- node attributes ---

// What typecheck learned about one node, packed into a byte so the
// Attributes section can carry it and a trusted load never re-derives it.
//
//   bits 0-2  the node's static output Type_Kind
//   bit 3     transitively pure: this node and every node beneath it
//             compute their answer from the program alone — no app, no
//             context, no callback frame, no randomness. Such a node
//             resolves to the same value every time it is reached.
//   bit 4     verify elidable: the task is pure, so the value handed to
//             verify is one the engine just built itself. verify guards
//             answers that come from outside (see verify.odin); checking
//             the engine against its own construction proves nothing.
//   bit 5     run-state determined: weaker than pure and far more common.
//             The node reads the run context and callback frames but
//             touches nothing else — no app, no clock, no randomness, and
//             it changes nothing. Two resolutions of such a node give the
//             same answer as long as the run state has not moved, which is
//             what makes it safe to memoize. Every pure node is also
//             run-state determined; collapse has usually folded the pure
//             ones away by the time a program ships, so this is the bit
//             that does the work.
//   bits 6-7  reserved, zero
//
// A program may carry no attributes at all. Every reader below answers
// conservatively in that case — nothing is pure, nothing is elidable — so
// an attribute-less program is slower and never wrong.
ATTRIBUTE_TYPE_MASK :: u8(0b0000_0111)
ATTRIBUTE_PURE :: u8(1 << 3)
ATTRIBUTE_VERIFY_ELIDABLE :: u8(1 << 4)
ATTRIBUTE_RUN_STATE_DETERMINED :: u8(1 << 5)

// Kinds that are not pure — they read state the program does not carry —
// but that only read it: same run state, same answer, and nothing observed
// anywhere else. This list is deliberately short and explicit. A kind
// belongs here only if it cannot write context, cannot touch the App,
// cannot consult a clock or a random source, and cannot record a finding;
// anything else must stay off it, because a node wrongly listed here gets
// its value reused instead of recomputed.
reads_run_state_only :: proc(kind: Kind) -> bool {
	#partial switch kind {
	case .Context_Get, .Context_Exists, .Context_Type:
		return true
	}
	return false
}

attribute_of :: proc(program: Program, index: u32) -> u8 {
	if int(index) >= len(program.attributes) {
		return 0
	}
	return program.attributes[index]
}

// True when the node and everything beneath it resolve from the program
// alone, so its value may be computed once and reused for the whole run.
node_is_pure :: proc(program: Program, index: u32) -> bool {
	return attribute_of(program, index) & ATTRIBUTE_PURE != 0
}

// True when the node's output-verification step cannot tell the engine
// anything it does not already know.
node_verify_elidable :: proc(program: Program, index: u32) -> bool {
	return attribute_of(program, index) & ATTRIBUTE_VERIFY_ELIDABLE != 0
}

// True when the node resolves to the same value for as long as the run
// state holds still, so the engine may compute it once per state.
node_is_run_state_determined :: proc(program: Program, index: u32) -> bool {
	return attribute_of(program, index) & ATTRIBUTE_RUN_STATE_DETERMINED != 0
}

// --- tagged operands ---

// An operand is a u32 tagged in its top 2 bits; the payload is the low 30
// bits. Node refs index the node table (and always point strictly below
// the referencing node), const refs index the const pool, text refs index
// the string table, and immediates carry the payload itself (toggles,
// log levels, small integers).
Operand_Tag :: enum u8 {
	Node      = 0,
	Const     = 1,
	Text      = 2,
	Immediate = 3,
}

// The payload cap: indices and immediates must stay below 2^30.
OPERAND_PAYLOAD_LIMIT :: u32(1) << 30

operand_tag :: proc(operand: u32) -> Operand_Tag {
	return Operand_Tag(operand >> 30)
}

operand_payload :: proc(operand: u32) -> u32 {
	return operand & (OPERAND_PAYLOAD_LIMIT - 1)
}

node_operand :: proc(index: u32) -> u32 {
	assert(index < OPERAND_PAYLOAD_LIMIT, "node index exceeds the 30-bit operand payload")
	return u32(Operand_Tag.Node) << 30 | index
}

const_operand :: proc(index: u32) -> u32 {
	assert(index < OPERAND_PAYLOAD_LIMIT, "const index exceeds the 30-bit operand payload")
	return u32(Operand_Tag.Const) << 30 | index
}

text_operand :: proc(index: u32) -> u32 {
	assert(index < OPERAND_PAYLOAD_LIMIT, "string index exceeds the 30-bit operand payload")
	return u32(Operand_Tag.Text) << 30 | index
}

immediate_operand :: proc(value: u32) -> u32 {
	assert(value < OPERAND_PAYLOAD_LIMIT, "immediate exceeds the 30-bit operand payload")
	return u32(Operand_Tag.Immediate) << 30 | value
}

// How a loaded program came by its backing buffer, and so what destroy
// owes it. A buffer the program did not allocate must never be freed as if
// it had: an aliased caller slice, a compiled-in constant, and a memory
// mapping each end differently.
Ownership :: enum {
	None, // authoring form: bytes is nil, the pools are someone else's
	Owned, // load allocated this buffer (it had to copy for alignment)
	Borrowed, // the caller's buffer, aliased in place; the caller frees it
	Mapped, // someone else's mapping; `release` gives it back
}

// A program either carries its backing buffer (loaded form: nodes,
// operands, consts, and attributes are casts into bytes) or aliases pools
// it does not own (authoring form: the Builder's tables, bytes = nil).
// destroy releases only what ownership says is the program's to release.
Program :: struct {
	bytes:      []byte, // 8-aligned backing buffer; nil for an authoring-side view
	ownership:  Ownership,
	flags:      Program_Flags, // what the header claims; see Program_Flag
	root:       u32,
	nodes:      []Node,
	operands:   []u32,
	consts:     []f64,
	strings:    []string, // one allocation; each entry slices the blob (loaded form)
	attributes: []u8, // one per node, or empty; see Node_Attribute
	// How a .Mapped buffer is given back. The engine never maps files
	// itself — whoever mapped these bytes knows how to unmap them, and
	// keeping that here means the engine needs no platform code to run a
	// program straight out of a mapping.
	release:    proc(bytes: []byte),
}

// Releases a loaded program: the strings slice always, and the backing
// buffer only when the program owns it. The string contents and the
// attributes live inside bytes, so there is nothing else to free.
destroy :: proc(program: ^Program, allocator := context.allocator) {
	delete(program.strings, allocator)
	switch program.ownership {
	case .Owned:
		delete(program.bytes, allocator)
	case .Mapped:
		if program.release != nil {
			program.release(program.bytes)
		}
	case .Borrowed, .None:
	// Someone else's memory. Leave it alone.
	}
	program^ = {}
}

// The node's operand slice. Returns nil when the recorded range escapes
// the pool (never after a successful load or typecheck).
operands_of :: proc(program: Program, node: Node) -> []u32 {
	if u64(node.first) + u64(node.count) > u64(len(program.operands)) {
		return nil
	}
	return program.operands[node.first:node.first + u32(node.count)]
}
