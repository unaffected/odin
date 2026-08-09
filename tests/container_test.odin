package tests

// Format v6 coverage: the section directory, the attributes it carries, the
// capability bits, and the trust boundary between bytes this process made
// and bytes it merely received.
//
// The container's whole promise is that it can grow without breaking
// readers, so the load-bearing test here is the one proving an unknown
// section is skipped rather than refused.

import "core:slice"
import "core:testing"

import "../engine"

@(private = "file")
HEADER_SIZE :: 16

@(private = "file")
DIRECTORY_ENTRY_SIZE :: 12

// greater(number(10), number(5)) again — a program small enough to rebuild
// a container around by hand.
@(private = "file")
sample :: proc(test: ^testing.T) -> []byte {
	hand: Hand
	left := hand_push(&hand, .Number, engine.immediate_operand(10))
	right := hand_push(&hand, .Number, engine.immediate_operand(5))
	root := hand_push(&hand, .Greater, engine.node_operand(left), engine.node_operand(right))
	binary, encode_error := engine.encode(hand_program(&hand, root))
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	return binary
}

@(private = "file")
put_u16 :: proc(binary: []byte, offset: int, value: u16) {
	binary[offset] = u8(value)
	binary[offset + 1] = u8(value >> 8)
}

@(private = "file")
put_u32 :: proc(binary: []byte, offset: int, value: u32) {
	binary[offset] = u8(value)
	binary[offset + 1] = u8(value >> 8)
	binary[offset + 2] = u8(value >> 16)
	binary[offset + 3] = u8(value >> 24)
}

@(private = "file")
get_u16 :: proc(binary: []byte, offset: int) -> u16 {
	return u16(binary[offset]) | u16(binary[offset + 1]) << 8
}

@(private = "file")
get_u32 :: proc(binary: []byte, offset: int) -> u32 {
	return u32(binary[offset]) | u32(binary[offset + 1]) << 8 | u32(binary[offset + 2]) << 16 | u32(binary[offset + 3]) << 24
}

// Rebuilds a program's container with one extra directory entry appended,
// shifting every section to make room. The added section's bytes go at the
// end, so the "no trailing data" rule stays satisfied.
@(private = "file")
with_extra_section :: proc(binary: []byte, id: u16, payload: []byte, allocator := context.allocator) -> []byte {
	count := int(get_u16(binary, 12))
	shift := DIRECTORY_ENTRY_SIZE
	// Keep every section's 8-alignment by shifting a multiple of 8.
	for shift % 8 != 0 {
		shift += DIRECTORY_ENTRY_SIZE
	}
	grown := make([]byte, len(binary) + shift + len(payload), allocator)

	copy(grown[:HEADER_SIZE], binary[:HEADER_SIZE])
	put_u16(grown, 12, u16(count + 1))

	// Existing entries, offsets pushed out by the shift.
	for index in 0 ..< count {
		source := HEADER_SIZE + index * DIRECTORY_ENTRY_SIZE
		target := HEADER_SIZE + index * DIRECTORY_ENTRY_SIZE
		put_u16(grown, target, get_u16(binary, source))
		put_u16(grown, target + 2, 0)
		put_u32(grown, target + 4, get_u32(binary, source + 4) + u32(shift))
		put_u32(grown, target + 8, get_u32(binary, source + 8))
	}

	// The new entry, describing bytes parked after everything else.
	entry := HEADER_SIZE + count * DIRECTORY_ENTRY_SIZE
	put_u16(grown, entry, id)
	put_u16(grown, entry + 2, 0)
	put_u32(grown, entry + 4, u32(len(binary) + shift))
	put_u32(grown, entry + 8, u32(len(payload)))

	// Everything after the original directory, moved out by the shift.
	original_directory_end := HEADER_SIZE + count * DIRECTORY_ENTRY_SIZE
	copy(grown[original_directory_end + shift:], binary[original_directory_end:])
	copy(grown[len(binary) + shift:], payload)
	return grown
}

@(test)
load_skips_an_unknown_section :: proc(test: ^testing.T) {
	// The point of a section directory: a reader meeting a section it has
	// never heard of carries on. Without this, every future addition to the
	// AST — imports, source spans, docs — would be a breaking change.
	binary := sample(test)
	defer delete(binary)

	grown := with_extra_section(binary, 4242, {0xDE, 0xAD, 0xBE, 0xEF})
	defer delete(grown)

	loaded, load_error := engine.load(grown, .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

@(test)
load_rejects_overlapping_sections :: proc(test: ^testing.T) {
	binary := sample(test)
	defer delete(binary)

	// Point the operand section at the node section's bytes.
	nodes_offset, _, _ := section_span(binary, .Nodes)
	count := int(get_u16(binary, 12))
	for index in 0 ..< count {
		entry := HEADER_SIZE + index * DIRECTORY_ENTRY_SIZE
		if engine.Section_Id(get_u16(binary, entry)) == .Operands {
			put_u32(binary, entry + 4, u32(nodes_offset))
		}
	}

	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)
}

@(test)
load_rejects_a_duplicated_section :: proc(test: ^testing.T) {
	binary := sample(test)
	defer delete(binary)

	// A second Nodes section, describing no bytes, is still two answers to
	// one question.
	grown := with_extra_section(binary, u16(engine.Section_Id.Nodes), {})
	defer delete(grown)

	_, load_error := engine.load(grown)
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)
}

@(test)
encode_stamps_validated :: proc(test: ^testing.T) {
	binary := sample(test)
	defer delete(binary)

	loaded, load_error := engine.load(binary, .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	testing.expect(test, engine.Program_Flag.Validated in loaded.flags, "encode typechecks, so it must say so")
	testing.expect(test, !engine.uses_data(&loaded), "a program with no data task must not claim the capability")
}

@(test)
the_capability_bit_answers_for_the_node_scan :: proc(test: ^testing.T) {
	// resource.create is a data task, so the header must carry Needs_Data
	// and uses_data must read it back without walking the nodes.
	hand: Hand
	name := hand_push(&hand, .Text, engine.text_operand(0))
	root := hand_push(&hand, .Resource_Create, engine.node_operand(name))
	program := hand_program(&hand, root)
	append(&hand.strings, "widget")
	program.strings = hand.strings[:]

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	defer delete(binary)
	loaded, load_error := engine.load(binary, .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	testing.expect(test, engine.uses_data(&loaded), "a program running a data task needs the data capability")
}

@(test)
load_rejects_a_forged_capability_bit :: proc(test: ^testing.T) {
	// Clearing Needs_Data would let a data program run against an App that
	// was never asked for the capability. Untrusted bytes do not get to
	// under-declare what they need.
	hand: Hand
	name := hand_push(&hand, .Text, engine.text_operand(0))
	root := hand_push(&hand, .Resource_Create, engine.node_operand(name))
	program := hand_program(&hand, root)
	append(&hand.strings, "widget")
	program.strings = hand.strings[:]

	binary, encode_error := engine.encode(program)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	defer delete(binary)

	put_u16(binary, 6, 0) // wipe every flag, Needs_Data included
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Capability)
}

@(test)
load_rejects_forged_attributes :: proc(test: ^testing.T) {
	// The attributes section decides whether verify runs and whether a
	// value may be reused, so an untrusted program does not get to write
	// its own. What it claims must match what typecheck derives.
	binary := sample(test)
	defer delete(binary)

	attributes_offset, attributes_length, found := section_span(binary, .Attributes)
	testing.expect(test, found, "encode must emit an attributes section")
	testing.expect(test, attributes_length == 3, "one attribute per node")

	binary[attributes_offset] ~= engine.ATTRIBUTE_RUN_STATE_DETERMINED
	_, load_error := engine.load(binary)
	testing.expect_value(test, load_error, engine.Load_Error.Invalid_Attributes)
}

@(test)
a_trusted_load_takes_attributes_as_given :: proc(test: ^testing.T) {
	// The same forgery, loaded as trusted: no typecheck runs, so nothing
	// contradicts it. This is the whole point of the trust boundary — and
	// the reason .Trusted is only ever a statement about provenance.
	binary := sample(test)
	defer delete(binary)

	attributes_offset, _, _ := section_span(binary, .Attributes)
	binary[attributes_offset] ~= engine.ATTRIBUTE_RUN_STATE_DETERMINED

	loaded, load_error := engine.load(binary, .Trusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)
}

@(test)
a_trusted_load_still_refuses_corrupt_structure :: proc(test: ^testing.T) {
	// Trust buys skipping the typecheck, never the structural checks: the
	// casts that follow are what turns a short buffer into a wild read.
	binary := sample(test)
	defer delete(binary)

	_, load_error := engine.load(binary[:len(binary) - 8], .Trusted)
	testing.expect_value(test, load_error, engine.Load_Error.Truncated)

	binary[0] = 'X'
	_, magic_error := engine.load(binary, .Trusted)
	testing.expect_value(test, magic_error, engine.Load_Error.Bad_Magic)
}

@(test)
a_program_without_attributes_still_loads :: proc(test: ^testing.T) {
	// Attributes are an optimisation, not a requirement. A program missing
	// them must run — just without the elisions they would have bought.
	binary := sample(test)
	defer delete(binary)

	// Drop the attributes entry by rewriting the directory without it, and
	// shrink the buffer to end where the attributes did (they are emitted
	// last, so nothing else moves).
	count := int(get_u16(binary, 12))
	attributes_offset, attributes_length, found := section_span(binary, .Attributes)
	testing.expect(test, found, "encode must emit an attributes section")
	testing.expect(test, attributes_offset + attributes_length == len(binary), "attributes are emitted last")

	kept := make([dynamic]u8, 0, len(binary), context.temp_allocator)
	append(&kept, ..binary[:attributes_offset])
	put_u16(kept[:], 12, u16(count - 1))
	target := HEADER_SIZE
	for index in 0 ..< count {
		entry := HEADER_SIZE + index * DIRECTORY_ENTRY_SIZE
		if engine.Section_Id(get_u16(binary, entry)) == .Attributes {
			continue
		}
		copy(kept[target:target + DIRECTORY_ENTRY_SIZE], binary[entry:entry + DIRECTORY_ENTRY_SIZE])
		target += DIRECTORY_ENTRY_SIZE
	}
	// The vacated directory slot becomes padding; every section keeps its
	// original offset, so only the trailing attributes are gone.
	for position in target ..< HEADER_SIZE + count * DIRECTORY_ENTRY_SIZE {
		kept[position] = 0
	}

	loaded, load_error := engine.load(kept[:], .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)
	testing.expect(test, len(loaded.attributes) == 0, "the program carries no attributes")
	testing.expect(
		test,
		!engine.node_verify_elidable(loaded, loaded.root),
		"with nothing recorded, every node must answer conservatively",
	)

	value, run_error := engine.run(&loaded, engine.App{})
	testing.expect_value(test, run_error, engine.Run_Error.None)
	testing.expect_value(test, value.(bool), true)
}

@(test)
attributes_record_purity_and_type :: proc(test: ^testing.T) {
	binary := sample(test)
	defer delete(binary)

	loaded, load_error := engine.load(binary, .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	// greater over two literals: every node is pure, so every node is also
	// run-state determined and has an elidable verify.
	for index in 0 ..< u32(len(loaded.nodes)) {
		testing.expect(test, engine.node_is_pure(loaded, index), "a literal tree is pure throughout")
		testing.expect(test, engine.node_is_run_state_determined(loaded, index), "pure implies run-state determined")
		testing.expect(test, engine.node_verify_elidable(loaded, index), "a pure task verifies itself against itself")
	}
	testing.expect_value(
		test,
		engine.Type_Kind(engine.attribute_of(loaded, loaded.root) & engine.ATTRIBUTE_TYPE_MASK),
		engine.Type_Kind.Toggle,
	)
}

@(test)
re_encoding_a_loaded_program_is_byte_identical :: proc(test: ^testing.T) {
	// The container is deterministic: same program in, same bytes out,
	// directory and all.
	binary := sample(test)
	defer delete(binary)

	loaded, load_error := engine.load(binary, .Untrusted, .Borrowed)
	testing.expect_value(test, load_error, engine.Load_Error.None)
	defer engine.destroy(&loaded)

	again, encode_error := engine.encode(loaded)
	testing.expect_value(test, encode_error, engine.Load_Error.None)
	defer delete(again)
	testing.expect(test, slice.equal(binary, again), "re-encoding must reproduce the container exactly")
}
