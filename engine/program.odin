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
// that carries the data capability.
uses_data :: proc(program: ^Program) -> bool {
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

// A program either owns its backing buffer (loaded form: nodes, operands,
// and consts are casts into bytes) or aliases pools it does not own
// (authoring form: the Builder's tables, bytes = nil). destroy frees only
// what the program owns.
Program :: struct {
	bytes:    []byte, // owned, 8-aligned backing buffer; nil for an authoring-side view
	root:     u32,
	nodes:    []Node,
	operands: []u32,
	consts:   []f64,
	strings:  []string, // one allocation; each entry slices the blob (loaded form)
}

// Frees a loaded program: the strings slice and the backing buffer. The
// string contents live inside bytes, so there is nothing else to free.
destroy :: proc(program: ^Program, allocator := context.allocator) {
	delete(program.strings, allocator)
	delete(program.bytes, allocator)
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
