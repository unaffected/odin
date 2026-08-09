package tests

// Format v5 coverage: a synthetic program carrying every Kind round-trips
// byte-for-byte, and the builder's const pool deduplicates.

import "core:slice"
import "core:testing"

import "../compiler"
import "../engine"
import "../schema"

@(private = "file")
EXAMPLE_SCHEMAS := [?]struct {
	name:   string,
	source: string,
} {
	{"damage", #load("../examples/basics/damage.json", string)},
	{"fizzbuzz", #load("../examples/basics/fizzbuzz.json", string)},
	{"github-score", #load("../examples/requests/github-score.json", string)},
	{"health-check", #load("../examples/requests/health-check.json", string)},
	{"signup", #load("../examples/validation/signup.json", string)},
	{"threshold", #load("../examples/basics/threshold.json", string)},
	{"inventory", #load("../examples/data/inventory.json", string)},
	{"leaderboard", #load("../examples/data/leaderboard.json", string)},
}

@(test)
every_example_round_trips :: proc(test: ^testing.T) {
	for example in EXAMPLE_SCHEMAS {
		program, report, ok := compiler.compile(transmute([]byte)example.source)
		testing.expectf(test, ok, "%s must compile: %v", example.name, report.problems)
		compiler.destroy_report(&report)
		if !ok {
			continue
		}
		defer engine.destroy(&program)

		binary, encode_error := engine.encode(program)
		testing.expect_value(test, encode_error, engine.Load_Error.None)
		loaded, load_error := engine.load(binary)
		testing.expect_value(test, load_error, engine.Load_Error.None)
		defer engine.destroy(&loaded)

		testing.expectf(test, loaded.root == program.root, "%s: root must survive", example.name)
		testing.expectf(test, slice.equal(loaded.nodes, program.nodes), "%s: nodes must survive", example.name)
		testing.expectf(test, slice.equal(loaded.operands, program.operands), "%s: operands must survive", example.name)
		testing.expectf(test, slice.equal(loaded.consts, program.consts), "%s: consts must survive", example.name)
		testing.expectf(test, slice.equal(binary, loaded.bytes), "%s: the loaded program must alias its own encoding", example.name)
	}
}

// Hand-builds one program containing every registered Kind, postorder,
// with a root List referencing every other node so the whole table is
// reachable. Synthetic on purpose: the compiler's collapse pass would
// fold most of these away (a bare noop always folds to null), but the
// format must round-trip anything the typechecker accepts.
@(private = "file")
every_kind_program :: proc(hand: ^Hand) -> engine.Program {
	key := u32(0)
	message := u32(1)
	greeting := u32(2)
	pattern := u32(3)

	noop := hand_push(hand, .Noop)
	null := hand_push(hand, .Null)
	yes := hand_push(hand, .Toggle, engine.immediate_operand(1))
	two := hand_push(hand, .Number, engine.immediate_operand(2))
	half := hand_push(hand, .Number, engine.const_operand(const_index(hand, 3.5)))
	hi := hand_push(hand, .Text, engine.text_operand(greeting))
	pair := hand_push(hand, .List, engine.node_operand(two), engine.node_operand(half))
	record := hand_push(hand, .Dictionary, engine.text_operand(key), engine.node_operand(hi))

	hand_push(hand, .Sum, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Product, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Quotient, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Remainder, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Equal, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Greater, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .All, engine.node_operand(yes))
	hand_push(hand, .Some, engine.node_operand(yes))
	hand_push(hand, .None, engine.node_operand(yes))
	hand_push(hand, .Log, engine.text_operand(message), engine.immediate_operand(u32(engine.Log_Level.Info)))
	hand_push(hand, .Sequence, engine.node_operand(noop), engine.node_operand(null))
	hand_push(hand, .Conditional, engine.node_operand(yes), engine.node_operand(two))
	hand_push(hand, .Random, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Greater_Or_Equal, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Less, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Less_Or_Equal, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Between, engine.node_operand(two), engine.node_operand(half), engine.node_operand(half))
	hand_push(hand, .Between_Or_Equal, engine.node_operand(two), engine.node_operand(half), engine.node_operand(half))
	hand_push(hand, .Is_Type, engine.node_operand(two), engine.immediate_operand(2))
	hand_push(hand, .Positive, engine.node_operand(two))
	hand_push(hand, .Negative, engine.node_operand(two))
	hand_push(hand, .Integer, engine.node_operand(two))
	hand_push(hand, .Multiple_Of, engine.node_operand(two), engine.node_operand(half))
	hand_push(hand, .Contains, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Starts_With, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Ends_With, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Matches, engine.node_operand(hi), engine.text_operand(pattern))
	hand_push(hand, .Length, engine.node_operand(hi))
	hand_push(hand, .Guard, engine.node_operand(yes), engine.text_operand(message))
	hand_push(hand, .Context_Get, engine.node_operand(hi))
	hand_push(hand, .Context_Set, engine.node_operand(hi), engine.node_operand(two))
	hand_push(hand, .Context_Exists, engine.node_operand(hi))
	hand_push(hand, .Context_Type, engine.node_operand(hi))
	hand_push(hand, .Reduce, engine.node_operand(pair), engine.node_operand(two), engine.node_operand(two))
	hand_push(hand, .Get, engine.node_operand(record), engine.node_operand(hi))
	hand_push(hand, .Replace, engine.node_operand(hi), engine.node_operand(hi), engine.node_operand(hi), engine.immediate_operand(1))
	hand_push(hand, .Request_Send, engine.node_operand(record))
	hand_push(hand, .Header_Get, engine.node_operand(record), engine.node_operand(hi))
	hand_push(hand, .Header_Set, engine.node_operand(record), engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Json_Parse, engine.node_operand(hi))
	hand_push(hand, .Json_Print, engine.node_operand(two))
	hand_push(hand, .Rule, engine.node_operand(yes), engine.node_operand(hi), engine.text_operand(message), engine.immediate_operand(0), engine.node_operand(record))
	// Verify in its dynamic form, whose node.flags is 1: the only node in
	// the table with a non-zero flags byte, so this program also proves
	// flags survive encode/load byte for byte.
	verify := hand_push(hand, .Verify, engine.node_operand(record), engine.node_operand(record))
	hand.nodes[verify].flags = engine.VERIFY_DYNAMIC_SCHEMA
	hand_push(hand, .Casing, engine.node_operand(hi), engine.immediate_operand(0))
	hand_push(hand, .Charset, engine.node_operand(hi), engine.immediate_operand(0))
	hand_push(hand, .Trimmed, engine.node_operand(hi))
	hand_push(hand, .Finite, engine.node_operand(two))
	hand_push(hand, .Parse_Date, engine.node_operand(hi))
	hand_push(hand, .Checksum, engine.node_operand(hi), engine.immediate_operand(0))
	hand_push(hand, .Map, engine.node_operand(pair), engine.node_operand(two))
	hand_push(hand, .Filter, engine.node_operand(pair), engine.node_operand(yes))
	hand_push(hand, .Each, engine.node_operand(pair), engine.node_operand(yes))
	hand_push(hand, .Sorted, engine.node_operand(pair), engine.immediate_operand(0))
	hand_push(hand, .Unique, engine.node_operand(pair))
	hand_push(hand, .Contains_All, engine.node_operand(pair), engine.node_operand(pair))
	hand_push(hand, .Contains_Any, engine.node_operand(pair), engine.node_operand(pair))
	hand_push(hand, .In_Set, engine.node_operand(two), engine.node_operand(pair))
	hand_push(hand, .Empty, engine.node_operand(two))
	hand_push(hand, .Service_Check, engine.text_operand(key), engine.node_operand(record))
	hand_push(hand, .Dns_Resolve, engine.node_operand(hi))
	hand_push(hand, .Reachable, engine.node_operand(hi))
	field_kind := u32(4) // "text", appended below
	hand_push(hand, .Resource_Create, engine.node_operand(hi))
	hand_push(hand, .Field_Create, engine.node_operand(hi), engine.node_operand(hi), engine.text_operand(field_kind), engine.immediate_operand(0))
	hand_push(hand, .Record_Create, engine.node_operand(hi), engine.node_operand(record))
	hand_push(hand, .Record_Get, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Record_Find, engine.node_operand(hi), engine.node_operand(pair), engine.text_operand(key), engine.immediate_operand(0), engine.immediate_operand(0), engine.immediate_operand(0))
	hand_push(hand, .Resource_Get, engine.node_operand(hi))
	hand_push(hand, .Resource_Find)
	hand_push(hand, .Resource_Update, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Resource_Delete, engine.node_operand(hi))
	hand_push(hand, .Field_Get, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Field_Find, engine.node_operand(hi))
	hand_push(hand, .Field_Update, engine.node_operand(hi), engine.node_operand(hi), engine.text_operand(field_kind))
	hand_push(hand, .Field_Delete, engine.node_operand(hi))
	hand_push(hand, .Index_Create, engine.node_operand(hi), engine.node_operand(hi), engine.node_operand(pair))
	hand_push(hand, .Index_Delete, engine.node_operand(hi))
	hand_push(hand, .Record_Update, engine.node_operand(hi), engine.node_operand(hi), engine.node_operand(record))
	hand_push(hand, .Record_Delete, engine.node_operand(hi), engine.node_operand(hi))
	hand_push(hand, .Record_Count, engine.node_operand(hi))

	everything := make([dynamic]u32, context.temp_allocator)
	for position in 0 ..< len(hand.nodes) {
		append(&everything, engine.node_operand(u32(position)))
	}
	root := hand_push(hand, .List, ..everything[:])
	append(&hand.strings, "key", "msg", "hi", "^h", "text")
	return hand_program(hand, root)
}

@(test)
every_kind_round_trips_byte_for_byte :: proc(test: ^testing.T) {
	hand: Hand
	original := every_kind_program(&hand)

	// The synthetic table must actually cover the whole enum.
	seen: [engine.Kind]bool
	for node in original.nodes {
		seen[node.kind] = true
	}
	for kind in engine.Kind {
		if kind == .Invalid {
			continue
		}
		testing.expectf(test, seen[kind], "the synthetic program must exercise %v", kind)
	}

	testing.expect_value(test, engine.typecheck(original), engine.Load_Error.None)

	binary, encode_error := engine.encode(original)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	// Structural equality, then byte equality of the re-encoding.
	testing.expect_value(test, loaded.root, original.root)
	testing.expect(test, slice.equal(loaded.nodes, original.nodes), "nodes must survive the round trip")
	testing.expect(test, slice.equal(loaded.operands, original.operands), "operands must survive the round trip")
	testing.expect(test, slice.equal(loaded.consts, original.consts), "consts must survive the round trip")
	testing.expect_value(test, len(loaded.strings), len(original.strings))
	for text, position in original.strings {
		testing.expect_value(test, loaded.strings[position], text)
	}

	binary_again, encode_again_error := engine.encode(loaded)
	testing.expect_value(test, encode_again_error, engine.Load_Error.None)
	defer delete(binary_again)
	testing.expect(test, slice.equal(binary, binary_again), "re-encoding a loaded program must be byte-identical")
}

@(test)
builder_deduplicates_consts_and_strings :: proc(test: ^testing.T) {
	builder := schema.make_builder(context.temp_allocator)
	first := schema.intern_const(&builder, 3.5)
	second := schema.intern_const(&builder, 3.5)
	testing.expect_value(test, first, second)
	testing.expect_value(test, len(builder.consts), 1)

	hello := schema.intern(&builder, "hello")
	hello_again := schema.intern(&builder, "hello")
	testing.expect_value(test, hello, hello_again)
	testing.expect_value(test, len(builder.strings), 1)
}
