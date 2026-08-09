package machine

// A Program is the compiled binary form of a blueprint: a flat, postorder
// table of fixed-size nodes plus a child-index pool and a string table.
// Children always appear before their parents, so every child index is
// strictly less than its parent's index: cycles are impossible by
// construction, and a single forward pass can type-check an entire program.

// Sentinel for "no node" (e.g. a conditional without an on_fail branch).
NIL_INDEX :: max(u32)

// Every component kind the engine knows how to run. A component's Kind is its
// stable identifier — the Specification carries it as `id`, and it is what
// the binary format stores for each node.
//
// To add a component, see catalog.odin.
Kind :: enum u8 {
	Invalid,
	Noop,
	Null,
	Boolean,
	Number,
	String,
	Array,
	Object,
	Sum,
	Product,
	Quotient,
	Remainder,
	Equals,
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
	Is_Null,
	Is_Boolean,
	Is_Number,
	Is_String,
	Is_Array,
	Is_Object,
	Is_Any,
	Positive,
	Negative,
	Integer,
	Divisible,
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
}

// One compiled component. The meaning of a/b/c depends on kind:
//
//   Null/Noop                        —
//   Boolean                          a = 0 or 1
//   Number                           value = the literal
//   String                           a = string index
//   Array                            a = child pool offset, b = element count
//   Object                           a = child pool offset, b = entry count
//                                    (the pool holds 2*b indices: key string
//                                    index then child index, per entry)
//   Sum/Product/Quotient/Remainder   a, b = operand nodes
//   Equals/Greater/Greater_Or_Equal/
//   Less/Less_Or_Equal               a, b = operand nodes
//   Between/Between_Or_Equal         a = value, b = minimum, c = maximum (operand nodes)
//   Is_Null/.../Is_Any               a = the examined node
//   Positive/Negative/Integer        a = the examined node
//   Divisible                        a = value, b = divisor (operand nodes)
//   Contains/Starts_With/Ends_With   a, b = operand nodes (value, search text)
//   Matches                          a = value node, b = pattern string index
//   Length                           a = the measured node
//   Guard                            a = condition node, b = message string index
//   Context_Get                      a = key node, b = fallback node (NIL_INDEX if absent)
//   Context_Set                      a = key node, b = value node
//   Context_Exists/Context_Type      a = key node
//   Reduce                           a = list node, b = initial node, c = callback node
//   Get                              a = value node, b = path node, c = fallback node (NIL_INDEX if absent)
//   Replace                          a = text, b = match, c = replacement (operand nodes); value = 1 replaces all
//   Request_Send                     a = request node
//   Header_Get                       a = message node, b = name node, c = fallback node (NIL_INDEX if absent)
//   Header_Set                       a = message node, b = name node, c = value node
//   Json_Parse                       a = text node, b = fallback node (NIL_INDEX if absent)
//   Json_Print                       a = the printed node
//   All/Some/None/Sequence           a = child pool offset, b = child count
//   Log                              a = message string index, b = level
//   Conditional                      a = condition, b = on_pass, c = on_fail (NIL_INDEX if absent)
//   Random                           a = min, b = max (operand nodes)
Node :: struct {
	kind:    Kind,
	a, b, c: u32,
	value:   f64,
}

// Which of a/b/c a node uses as child-node references, per kind — the
// collapse pass and any future tooling walk programs through this table
// instead of re-deriving the a/b/c comment above.
Reference_Layout :: enum u8 {
	Leaf, // no node references (literals; string/log/boolean use a/b as data)
	One, // a = node (b/c data or unused)
	Two, // a, b = nodes
	Three, // a, b, c = nodes
	One_Optional, // a = node, b = optional node (NIL_INDEX when absent)
	Two_Optional, // a, b = nodes, c = optional node (NIL_INDEX when absent)
	Pool, // a = child pool offset, b = count
	Pair_Pool, // a = child pool offset, b = entry count (the pool holds 2*b indices)
}

reference_layouts := [Kind]Reference_Layout {
	.Invalid          = .Leaf,
	.Noop             = .Leaf,
	.Null             = .Leaf,
	.Boolean          = .Leaf,
	.Number           = .Leaf,
	.String           = .Leaf,
	.Array            = .Pool,
	.Object           = .Pair_Pool,
	.Sum              = .Two,
	.Product          = .Two,
	.Quotient         = .Two,
	.Remainder        = .Two,
	.Equals           = .Two,
	.Greater          = .Two,
	.All              = .Pool,
	.Some             = .Pool,
	.None             = .Pool,
	.Log              = .Leaf,
	.Sequence         = .Pool,
	.Conditional      = .Two_Optional,
	.Random           = .Two,
	.Greater_Or_Equal = .Two,
	.Less             = .Two,
	.Less_Or_Equal    = .Two,
	.Between          = .Three,
	.Between_Or_Equal = .Three,
	.Is_Null          = .One,
	.Is_Boolean       = .One,
	.Is_Number        = .One,
	.Is_String        = .One,
	.Is_Array         = .One,
	.Is_Object        = .One,
	.Is_Any           = .One,
	.Positive         = .One,
	.Negative         = .One,
	.Integer          = .One,
	.Divisible        = .Two,
	.Contains         = .Two,
	.Starts_With      = .Two,
	.Ends_With        = .Two,
	.Matches          = .One, // b = pattern string index (data)
	.Length           = .One,
	.Guard            = .One, // b = message string index (data)
	.Context_Get      = .One_Optional,
	.Context_Set      = .Two,
	.Context_Exists   = .One,
	.Context_Type     = .One,
	.Reduce           = .Three,
	.Get              = .Two_Optional,
	.Replace          = .Three,
	.Request_Send     = .One,
	.Header_Get       = .Two_Optional,
	.Header_Set       = .Three,
	.Json_Parse       = .One_Optional,
	.Json_Print       = .One,
}

Program :: struct {
	root:     u32,
	nodes:    []Node,
	children: []u32,
	strings:  []string,
}

destroy :: proc(program: ^Program, allocator := context.allocator) {
	for text in program.strings {
		delete(text, allocator)
	}
	delete(program.strings, allocator)
	delete(program.nodes, allocator)
	delete(program.children, allocator)
	program^ = {}
}
