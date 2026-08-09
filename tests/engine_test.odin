package tests

// Typecheck and runtime tests: the engine must reject corrupted, truncated,
// or ill-typed programs at load time, and fail with errors — never crash —
// at run time. These live outside the engine package because typecheck
// needs the task catalog, which the tasks package registers.

import "core:slice"
import "core:testing"

import "../tasks"
import "../engine"

// Importing tasks registers the catalogs; nothing here calls it.
_ :: tasks

// A hand-built program view over temp-allocated pools; encode turns it
// into real bytes. Building by hand (not through the compiler) lets these
// tests express structures the compiler would refuse to emit.
Hand :: struct {
	nodes:    [dynamic]engine.Node,
	operands: [dynamic]u32,
	consts:   [dynamic]f64,
	strings:  [dynamic]string,
}

hand_init :: proc(hand: ^Hand) {
	if hand.nodes == nil {
		hand.nodes = make([dynamic]engine.Node, context.temp_allocator)
	}
	if hand.operands == nil {
		hand.operands = make([dynamic]u32, context.temp_allocator)
	}
	if hand.consts == nil {
		hand.consts = make([dynamic]f64, context.temp_allocator)
	}
	if hand.strings == nil {
		hand.strings = make([dynamic]string, context.temp_allocator)
	}
}

hand_push :: proc(hand: ^Hand, kind: engine.Kind, operands: ..u32) -> u32 {
	hand_init(hand)
	first := u32(len(hand.operands))
	append(&hand.operands, ..operands)
	append(&hand.nodes, engine.Node{kind = kind, count = u16(len(operands)), first = first})
	return u32(len(hand.nodes) - 1)
}

hand_program :: proc(hand: ^Hand, root: u32) -> engine.Program {
	return {root = root, nodes = hand.nodes[:], operands = hand.operands[:], consts = hand.consts[:], strings = hand.strings[:]}
}

// greater(number(10), number(5)) — postorder, immediates for the numbers.
@(private = "file")
sample_program :: proc(hand: ^Hand) -> engine.Program {
	left := hand_push(hand, .Number, engine.immediate_operand(10))
	right := hand_push(hand, .Number, engine.immediate_operand(5))
	root := hand_push(hand, .Greater, engine.node_operand(left), engine.node_operand(right))
	return hand_program(hand, root)
}

@(private = "file")
sample_binary :: proc(test: ^testing.T, location := #caller_location) -> []byte {
	hand: Hand
	binary, encode_error := engine.encode(sample_program(&hand))
	testing.expect_value(test, encode_error, engine.Load_Error.None, loc = location)
	return binary
}

@(private = "file")
write_u32_at :: proc(binary: []byte, offset: int, value: u32) {
	binary[offset] = u8(value)
	binary[offset + 1] = u8(value >> 8)
	binary[offset + 2] = u8(value >> 16)
	binary[offset + 3] = u8(value >> 24)
}

@(private = "file")
read_u32_at :: proc(binary: []byte, offset: int) -> u32 {
	return u32(binary[offset]) | u32(binary[offset + 1]) << 8 | u32(binary[offset + 2]) << 16 | u32(binary[offset + 3]) << 24
}

// Where a section lives, read out of the directory rather than assumed.
// These tests corrupt specific bytes, so they need real offsets — but
// asking the container where a section is keeps them honest across layout
// changes instead of re-breaking on every one.
@(private)
section_span :: proc(binary: []byte, id: engine.Section_Id) -> (offset: int, length: int, found: bool) {
	HEADER_SIZE :: 16
	ENTRY_SIZE :: 12
	count := int(u32(binary[12]) | u32(binary[13]) << 8)
	for index in 0 ..< count {
		entry := HEADER_SIZE + index * ENTRY_SIZE
		if engine.Section_Id(u32(binary[entry]) | u32(binary[entry + 1]) << 8) == id {
			return int(read_u32_at(binary, entry + 4)), int(read_u32_at(binary, entry + 8)), true
		}
	}
	return 0, 0, false
}

// The directory entry's length field, for tests that need to make a
// section claim more than the buffer holds.
@(private = "file")
section_length_offset :: proc(binary: []byte, id: engine.Section_Id) -> int {
	HEADER_SIZE :: 16
	ENTRY_SIZE :: 12
	count := int(u32(binary[12]) | u32(binary[13]) << 8)
	for index in 0 ..< count {
		entry := HEADER_SIZE + index * ENTRY_SIZE
		if engine.Section_Id(u32(binary[entry]) | u32(binary[entry + 1]) << 8) == id {
			return entry + 8
		}
	}
	return -1
}

// The offset of one operand word in the pool.
@(private = "file")
operand_offset :: proc(binary: []byte, index: int) -> int {
	offset, _, _ := section_span(binary, .Operands)
	return offset + index * 4
}

@(test)
encode_load_round_trips :: proc(test: ^testing.T) {
	binary := sample_binary(test)

	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	binary_again, encode_error := engine.encode(loaded)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	defer delete(binary_again)
	testing.expect(test, slice.equal(binary, binary_again), "re-encoding a loaded program must be byte-identical")

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

@(test)
numbers_round_trip_through_the_const_pool :: proc(test: ^testing.T) {
	// 3.5 cannot ride as an immediate; it must travel the const pool.
	hand: Hand
	left := hand_push(&hand, .Number, engine.const_operand(const_index(&hand, 3.5)))
	right := hand_push(&hand, .Number, engine.const_operand(const_index(&hand, 3.5)))
	root := hand_push(&hand, .Sum, engine.node_operand(left), engine.node_operand(right))
	program := hand_program(&hand, root)

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(f64), 7.0)
}

const_index :: proc(hand: ^Hand, value: f64) -> u32 {
	hand_init(hand)
	for existing, position in hand.consts {
		if existing == value {
			return u32(position)
		}
	}
	append(&hand.consts, value)
	return u32(len(hand.consts) - 1)
}

// --- the corrupt-input table: every entry fails closed, nothing leaks ---

@(test)
load_rejects_bad_magic :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	binary[0] = 'X'
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Bad_Magic)
}

@(test)
load_rejects_bad_version :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	binary[4] = 99
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Bad_Version)
}

@(test)
load_rejects_truncated_data :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	_, load_error := engine.load(binary[:len(binary) - 4])
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)
}

@(test)
load_rejects_section_size_mismatch :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Claim one more node than the buffer holds.
	_, nodes_length, _ := section_span(binary, .Nodes)
	write_u32_at(binary, section_length_offset(binary, .Nodes), u32(nodes_length + 8))
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)
}

@(test)
load_rejects_trailing_data :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	extended := make([dynamic]u8, 0, len(binary) + 8, context.temp_allocator)
	append(&extended, ..binary)
	append(&extended, 0, 0, 0, 0, 0, 0, 0, 0) // keep 8-alignment honest

	// Bytes past the last section belong to nobody: the container says
	// exactly which ranges are program, and this is not one of them.
	_, load_error := engine.load(extended[:])
	testing.expect_value(test, load_error, engine.Load_Error.Trailing_Data)
}

@(test)
load_rejects_out_of_range_operand_index :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Patch the first Number's immediate into a const ref — no consts exist.
	write_u32_at(binary, operand_offset(binary, 0), engine.const_operand(5))
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Operand)
}

@(test)
load_rejects_wrong_tag_for_position :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Greater's first operand must be a node ref; make it an immediate.
	write_u32_at(binary, operand_offset(binary, 2), engine.immediate_operand(0))
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Operand)
}

@(test)
load_rejects_forward_node_reference :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Greater (node 2) referencing node 2: forward refs would allow cycles.
	write_u32_at(binary, operand_offset(binary, 2), engine.node_operand(2))
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Child)
}

@(test)
load_rejects_operand_run_outside_the_pool :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Node 2's `first` escapes the four-word pool.
	nodes_offset, _, _ := section_span(binary, .Nodes)
	write_u32_at(binary, nodes_offset + 2 * 8 + 4, 100)
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Operand)
}

@(test)
load_rejects_string_span_overflow :: proc(test: ^testing.T) {
	// A one-string program: text("hi"). The string table entry's length is
	// then inflated past the blob.
	hand: Hand
	root := hand_push(&hand, .Text, engine.text_operand(0))
	program := hand_program(&hand, root)
	append(&hand.strings, "hi")
	program.strings = hand.strings[:]

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	defer delete(binary)

	// The string table's one entry is (offset u32, length u32); inflate the
	// length past the end of the blob.
	table_offset, _, _ := section_span(binary, .String_Table)
	write_u32_at(binary, table_offset + 4, 99)
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_String)
}

@(test)
load_copies_a_misaligned_buffer :: proc(test: ^testing.T) {
	binary := sample_binary(test)
	defer delete(binary)

	// Rehouse the program at a deliberately odd address.
	backing := make([]byte, len(binary) + 8, context.temp_allocator)
	offset := int(uintptr(raw_data(backing)) % 8) == 7 ? 2 : 1
	misaligned := backing[offset:offset + len(binary)]
	copy(misaligned, binary)
	testing.expect(test, uintptr(raw_data(misaligned)) % 8 != 0, "the fixture must actually be misaligned")

	loaded, load_error := engine.load(misaligned)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)
	testing.expect(test, uintptr(raw_data(loaded.bytes)) % 8 == 0, "the copy path must produce an aligned buffer")
	testing.expect(test, raw_data(loaded.bytes) != raw_data(misaligned), "an unaligned source must be copied, not aliased")

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

// --- typecheck of hand-built views ---

@(test)
typecheck_rejects_forward_child_reference :: proc(test: ^testing.T) {
	hand: Hand
	one := hand_push(&hand, .Number, engine.immediate_operand(1))
	hand_push(&hand, .Greater, engine.node_operand(one), engine.node_operand(2)) // refers forward to node 2
	hand_push(&hand, .Number, engine.immediate_operand(2))
	program := hand_program(&hand, 1)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Child)
}

@(test)
typecheck_rejects_ill_typed_program :: proc(test: ^testing.T) {
	// conditional whose condition is a number, not a truth.
	hand: Hand
	condition := hand_push(&hand, .Number, engine.immediate_operand(1))
	on_pass := hand_push(&hand, .Noop)
	root := hand_push(&hand, .Conditional, engine.node_operand(condition), engine.node_operand(on_pass))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Type_Error)
}

@(test)
typecheck_rejects_root_out_of_range :: proc(test: ^testing.T) {
	hand: Hand
	hand_push(&hand, .Noop)
	program := hand_program(&hand, 5)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Root)
}

@(test)
typecheck_rejects_bad_string_index :: proc(test: ^testing.T) {
	hand: Hand
	root := hand_push(&hand, .Text, engine.text_operand(3)) // no strings exist
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
typecheck_rejects_invalid_boolean_encoding :: proc(test: ^testing.T) {
	// A toggle node must hold exactly 0 or 1.
	hand: Hand
	root := hand_push(&hand, .Toggle, engine.immediate_operand(7))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Toggle)
}

@(test)
typecheck_rejects_dictionary_with_bad_key_index :: proc(test: ^testing.T) {
	// dictionary operands are (text ref key, node ref child) pairs; a key
	// outside the string table must be refused.
	hand: Hand
	child := hand_push(&hand, .Number, engine.immediate_operand(1))
	root := hand_push(&hand, .Dictionary, engine.text_operand(9), engine.node_operand(child))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
typecheck_rejects_guard_with_bad_message_index :: proc(test: ^testing.T) {
	hand: Hand
	condition := hand_push(&hand, .Toggle, engine.immediate_operand(1))
	root := hand_push(&hand, .Guard, engine.node_operand(condition), engine.text_operand(4)) // no strings exist
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_String)
}

@(test)
typecheck_rejects_matches_with_invalid_pattern :: proc(test: ^testing.T) {
	// A binary carrying a pattern that does not compile must be refused at
	// load time, not discovered mid-run.
	hand: Hand
	value := hand_push(&hand, .Text, engine.text_operand(1))
	root := hand_push(&hand, .Matches, engine.node_operand(value), engine.text_operand(0))
	program := hand_program(&hand, root)
	append(&hand.strings, "(unclosed", "subject")
	program.strings = hand.strings[:]
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Pattern)
}

@(test)
typecheck_rejects_unregistered_kind :: proc(test: ^testing.T) {
	hand: Hand
	root := hand_push(&hand, .Invalid) // no runtime is ever registered for .Invalid
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.Invalid_Kind)
}

// --- runtime behavior ---

@(test)
run_reports_division_by_zero :: proc(test: ^testing.T) {
	hand: Hand
	left := hand_push(&hand, .Number, engine.immediate_operand(10))
	right := hand_push(&hand, .Number, engine.immediate_operand(0))
	root := hand_push(&hand, .Quotient, engine.node_operand(left), engine.node_operand(right))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	_, run_error := engine.run(&program, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.Division_By_Zero)
}

@(test)
run_rejects_lying_random_app :: proc(test: ^testing.T) {
	// The engine must verify the app's answer lies inside the requested
	// range — a app returning 999 for random(1, 6) is a failed effect.
	hand: Hand
	minimum := hand_push(&hand, .Number, engine.immediate_operand(1))
	maximum := hand_push(&hand, .Number, engine.immediate_operand(6))
	root := hand_push(&hand, .Random, engine.node_operand(minimum), engine.node_operand(maximum))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	lying_app := engine.App {
		random = proc(user: rawptr, minimum, maximum: f64) -> (f64, bool) {
			return 999, true
		},
	}
	_, run_error := engine.run(&program, lying_app)
	testing.expect_value(test, run_error, engine.Run_Error.Effect_Failed)
}

@(test)
run_rejects_inverted_random_range :: proc(test: ^testing.T) {
	hand: Hand
	minimum := hand_push(&hand, .Number, engine.immediate_operand(6))
	maximum := hand_push(&hand, .Number, engine.immediate_operand(1))
	root := hand_push(&hand, .Random, engine.node_operand(minimum), engine.node_operand(maximum))
	program := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	_, run_error := engine.run(&program, engine.default_app())
	testing.expect_value(test, run_error, engine.Run_Error.Invalid_Range)
}

@(test)
run_reports_missing_effect :: proc(test: ^testing.T) {
	// A program that logs, run against a app with no log capability: the
	// engine must fail the effect, not crash.
	hand: Hand
	root := hand_push(&hand, .Log, engine.text_operand(0), engine.immediate_operand(u32(engine.Log_Level.Info)))
	program := hand_program(&hand, root)
	append(&hand.strings, "hello")
	program.strings = hand.strings[:]
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	// A zero app has no log proc.
	_, run_error := engine.run(&program, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.Effect_Failed)
}

@(test)
composite_values_round_trip_through_the_binary :: proc(test: ^testing.T) {
	// list [number(1), toggle(true)] — hand-built, postorder.
	hand: Hand
	one := hand_push(&hand, .Number, engine.immediate_operand(1))
	yes := hand_push(&hand, .Toggle, engine.immediate_operand(1))
	root := hand_push(&hand, .List, engine.node_operand(one), engine.node_operand(yes))
	original := hand_program(&hand, root)
	testing.expect_value(test, engine.typecheck(original), engine.Load_Error.None)

	binary, encode_error := engine.encode(original)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	loaded, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expectf(
		test,
		engine.equal_values(value, []engine.Value{1.0, true}),
		"expected [1, true], got %v",
		value,
	)
}

@(test)
verify_output_checks_value_shapes :: proc(test: ^testing.T) {
	testing.expect_value(test, engine.verify_output(nil, .Null), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(true, .Toggle), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(1.5, .Number), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output("hi", .Text), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(nil, .Any), engine.Run_Error.None)
	testing.expect_value(test, engine.verify_output(true, .Number), engine.Run_Error.Invalid_Output)
	testing.expect_value(test, engine.verify_output(nil, .Toggle), engine.Run_Error.Invalid_Output)
}

@(test)
a_failed_guard_records_its_message_on_the_engine :: proc(test: ^testing.T) {
	hand: Hand
	condition := hand_push(&hand, .Toggle, engine.immediate_operand(0)) // false
	root := hand_push(&hand, .Guard, engine.node_operand(condition), engine.text_operand(0))
	program := hand_program(&hand, root)
	append(&hand.strings, "health must stay positive")
	program.strings = hand.strings[:]
	testing.expect_value(test, engine.typecheck(program), engine.Load_Error.None)

	running_engine := engine.Engine {
		program = &program,
	}
	_, run_error := engine.run(&running_engine)
	testing.expect_value(test, run_error, engine.Run_Error.Guard_Failed)
	testing.expect_value(test, running_engine.failed_guard_message, "health must stay positive")
}

@(test)
format_version_is_six :: proc(test: ^testing.T) {
	testing.expect_value(test, engine.FORMAT_VERSION, u16(6))
}
