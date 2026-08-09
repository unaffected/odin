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
//   All/Some/None/Sequence           a = child pool offset, b = child count
//   Log                              a = message string index, b = level
//   Conditional                      a = condition, b = on_pass, c = on_fail (NIL_INDEX if absent)
//   Random                           a = min, b = max (operand nodes)
Node :: struct {
	kind:    Kind,
	a, b, c: u32,
	value:   f64,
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
