package engine

// The binary program format (.rp), version 6: encode writes it, load reads
// and (unless told the bytes are trusted) typechecks it. Zero-copy on load:
// nodes, operands, consts, and attributes are casts straight into the
// buffer; strings are one small slice allocation pointing into the blob.
//
// The container is a section directory, not a fixed layout. A reader skips
// section ids it does not know, so the AST is open for extension — new
// sections (imports, source spans, docs) cost no version bump. Layout, all
// integers little-endian:
//
//   header (16 B)
//     [0..4)   magic "RTHL"
//     [4..6)   format version u16 = 6
//     [6..8)   flags u16 (see Program_Flag)
//     [8..12)  root node index u32
//     [12..14) section count u16
//     [14..16) reserved u16 (0)
//
//   directory, `section count` entries of 12 B each:
//     [0..2)   section id u16 (see Section_Id)
//     [2..4)   reserved u16 (0)
//     [4..8)   offset u32, from the start of the buffer
//     [8..12)  length u32, in bytes
//
//   sections, in any order, each aligned to its element:
//     Nodes         8 B each: kind u8 | flags u8 | count u16 | first u32
//     Operands      u32 each, tagged in the top 2 bits (see Operand_Tag)
//     Consts        f64 each, deduplicated at encode time
//     String_Table  (offset u32, length u32) each, into String_Blob
//     String_Blob   the UTF-8 bytes
//     Attributes    u8 per node, what typecheck learned (see Node_Attribute)
//
// A section may be omitted when it is empty; a reader treats a missing
// section as empty. Sections may not overlap each other or the directory,
// gaps between them are padding, and no bytes may follow the last section.
//
// The buffer a program is loaded from must be 8-byte aligned; load copies
// into an aligned allocation when handed an unaligned buffer (still at
// most one copy total).

import "core:mem"

MAGIC :: [4]u8{'R', 'T', 'H', 'L'}
FORMAT_VERSION: u16 : 6

@(private = "file")
HEADER_SIZE :: 16

@(private = "file")
DIRECTORY_ENTRY_SIZE :: 12

@(private = "file")
NODE_SIZE :: 8

// The sections this build knows. A reader must skip any id absent from
// this enum rather than refuse the program — that is what keeps the format
// open for extension.
Section_Id :: enum u16 {
	Nodes        = 1,
	Operands     = 2,
	Consts       = 3,
	String_Table = 4,
	String_Blob  = 5,
	Attributes   = 6,
}

// Header flags: facts the compiler establishes once so the runtime never
// recomputes them.
//
// Validated says encode typechecked these bytes before emitting them. It is
// the producer's claim about itself and nothing more — it is not evidence,
// and load never treats it as permission to skip a check. Trust is a
// property of where bytes came from (see Load_Trust), never of a bit inside
// them.
//
// Needs_Data is the first capability bit: true when any node runs a data
// task, so a host knows the program needs an App carrying the data
// capability without walking the node table to find out.
Program_Flag :: enum u16 {
	Validated  = 0,
	Needs_Data = 1,
}

Program_Flags :: bit_set[Program_Flag;u16]

// Whether load must re-establish a program's invariants or may take them as
// given. This is the platform's trust boundary: .Trusted is a claim about
// provenance — bytes this process just compiled, or bytes whose origin was
// authenticated — and never a claim the bytes make about themselves.
//
// Both modes always run the structural checks: magic, version, directory
// bounds, section alignment, and string spans. Those govern the casts that
// follow, so skipping them would turn a truncated file into arbitrary
// memory reads, and truncation (a partial copy, a torn write) is the
// realistic failure. Only the O(nodes) typecheck is elided.
Load_Trust :: enum {
	Untrusted,
	Trusted,
}

@(private = "file")
Section :: struct {
	id:        Section_Id,
	length:    int,
	alignment: int,
	offset:    int,
}

// Bytes of padding needed at `position` to reach `alignment`.
@(private = "file")
padding_for :: proc(position: int, alignment: int) -> int {
	return (alignment - position % alignment) % alignment
}

// encode writes a program's sections into one 8-aligned buffer. It refuses
// to emit an invalid program: the same typecheck load performs must pass
// first, so a stored program is valid by construction (authoring-side
// guarantee). On refusal the result is nil and error says why.
encode :: proc(program: Program, allocator := context.allocator) -> (binary: []byte, error: Load_Error) {
	// Typecheck once, and keep what it learned: the attributes section is
	// this pass's findings written down instead of discarded.
	attributes := make([]u8, len(program.nodes), context.temp_allocator)
	defer delete(attributes, context.temp_allocator)
	error = typecheck(program, attributes)
	if error != .None {
		return nil, error
	}

	blob_length := 0
	for text in program.strings {
		blob_length += len(text)
	}
	if len(program.nodes) >= int(OPERAND_PAYLOAD_LIMIT) ||
	   len(program.operands) >= int(max(u32)) ||
	   len(program.consts) >= int(OPERAND_PAYLOAD_LIMIT) ||
	   len(program.strings) >= int(OPERAND_PAYLOAD_LIMIT) ||
	   blob_length >= int(max(u32)) {
		return nil, .Truncated
	}

	// Only non-empty sections reach the directory; a reader treats a
	// missing section as empty.
	sections: [len(Section_Id)]Section
	section_count := 0
	add_section :: proc(sections: ^[len(Section_Id)]Section, count: ^int, id: Section_Id, length: int, alignment: int) {
		if length == 0 {
			return
		}
		sections[count^] = Section{id = id, length = length, alignment = alignment}
		count^ += 1
	}
	add_section(&sections, &section_count, .Nodes, len(program.nodes) * NODE_SIZE, 8)
	add_section(&sections, &section_count, .Operands, len(program.operands) * 4, 4)
	add_section(&sections, &section_count, .Consts, len(program.consts) * 8, 8)
	add_section(&sections, &section_count, .String_Table, len(program.strings) * 8, 4)
	add_section(&sections, &section_count, .String_Blob, blob_length, 1)
	add_section(&sections, &section_count, .Attributes, len(attributes), 1)

	position := HEADER_SIZE + section_count * DIRECTORY_ENTRY_SIZE
	for &section in sections[:section_count] {
		position += padding_for(position, section.alignment)
		section.offset = position
		position += section.length
	}
	total := position

	output, allocation_error := mem.alloc_bytes(total, 8, allocator)
	if allocation_error != nil {
		return nil, .Truncated
	}

	flags: Program_Flags = {.Validated}
	if program_needs_data(program) {
		flags += {.Needs_Data}
	}

	magic := MAGIC
	writer := Writer{output = output}
	write_bytes(&writer, magic[:])
	write_u16(&writer, FORMAT_VERSION)
	write_u16(&writer, transmute(u16)flags)
	write_u32(&writer, program.root)
	write_u16(&writer, u16(section_count))
	write_u16(&writer, 0)

	for section in sections[:section_count] {
		write_u16(&writer, u16(section.id))
		write_u16(&writer, 0)
		write_u32(&writer, u32(section.offset))
		write_u32(&writer, u32(section.length))
	}

	for section in sections[:section_count] {
		write_padding(&writer, section.offset)
		switch section.id {
		case .Nodes:
			for node in program.nodes {
				write_u8(&writer, u8(node.kind))
				write_u8(&writer, node.flags)
				write_u16(&writer, node.count)
				write_u32(&writer, node.first)
			}
		case .Operands:
			for operand in program.operands {
				write_u32(&writer, operand)
			}
		case .Consts:
			for constant in program.consts {
				write_u64(&writer, transmute(u64)constant)
			}
		case .String_Table:
			offset: u32 = 0
			for text in program.strings {
				write_u32(&writer, offset)
				write_u32(&writer, u32(len(text)))
				offset += u32(len(text))
			}
		case .String_Blob:
			for text in program.strings {
				write_bytes(&writer, transmute([]byte)text)
			}
		case .Attributes:
			write_bytes(&writer, attributes)
		}
	}
	assert(writer.position == len(output), "encode wrote a different size than it measured")

	return output, .None
}

// load decodes a program and, unless `trust` says otherwise, typechecks it.
//
// `ownership` says what the program may do with `data` when it can use it
// in place. .Owned hands the buffer over — destroy will free it, and the
// caller must not. .Borrowed lends it — the caller frees it, and must keep
// it alive for as long as the program is. .Mapped lends it the same way but
// gives it back through Program.release, which the caller sets after load.
//
// A buffer that is not 8-byte aligned cannot be used in place at all: load
// copies it into an aligned allocation, the program owns the copy whatever
// `ownership` asked for, and the caller keeps `data`.
//
// On any error the returned program is empty and nothing is leaked.
load :: proc(
	data: []byte,
	trust := Load_Trust.Untrusted,
	ownership := Ownership.Owned,
	allocator := context.allocator,
) -> (
	program: Program,
	error: Load_Error,
) {
	if len(data) < HEADER_SIZE {
		return {}, .Truncated
	}
	if data[0] != MAGIC[0] || data[1] != MAGIC[1] || data[2] != MAGIC[2] || data[3] != MAGIC[3] {
		return {}, .Bad_Magic
	}
	if read_u16(data, 4) != FORMAT_VERSION {
		return {}, .Bad_Version
	}
	flags := transmute(Program_Flags)read_u16(data, 6)
	root := read_u32(data, 8)
	section_count := int(read_u16(data, 12))

	directory_end := HEADER_SIZE + section_count * DIRECTORY_ENTRY_SIZE
	if directory_end > len(data) {
		return {}, .Truncated
	}

	// Every section is bounds- and alignment-checked in u64 before any of
	// it is cast, and no two may overlap. Gaps are padding; bytes after the
	// last section are not ours to interpret.
	found: [len(Section_Id)]Section
	found_count := 0
	occupied_end := directory_end
	for index in 0 ..< section_count {
		entry := HEADER_SIZE + index * DIRECTORY_ENTRY_SIZE
		id := Section_Id(read_u16(data, entry))
		offset := u64(read_u32(data, entry + 4))
		length := u64(read_u32(data, entry + 8))
		if offset + length > u64(len(data)) || offset < u64(directory_end) {
			return {}, .Truncated
		}
		for previous in found[:found_count] {
			if offset < u64(previous.offset + previous.length) && u64(previous.offset) < offset + length {
				return {}, .Truncated
			}
		}
		if int(offset + length) > occupied_end {
			occupied_end = int(offset + length)
		}
		// An id this build does not know is skipped, not refused: that is
		// how a v6 reader stays compatible with a richer writer.
		known := false
		switch id {
		case .Nodes, .Operands, .Consts, .String_Table, .String_Blob, .Attributes:
			known = true
		}
		if !known {
			continue
		}
		for previous in found[:found_count] {
			if previous.id == id {
				return {}, .Truncated
			}
		}
		found[found_count] = Section{id = id, offset = int(offset), length = int(length)}
		found_count += 1
	}
	if occupied_end != len(data) {
		return {}, .Trailing_Data
	}

	section_of :: proc(found: []Section, id: Section_Id) -> (offset: int, length: int) {
		for section in found {
			if section.id == id {
				return section.offset, section.length
			}
		}
		return 0, 0
	}
	nodes_offset, nodes_length := section_of(found[:found_count], .Nodes)
	operands_offset, operands_length := section_of(found[:found_count], .Operands)
	consts_offset, consts_length := section_of(found[:found_count], .Consts)
	table_offset, table_length := section_of(found[:found_count], .String_Table)
	blob_offset, blob_length := section_of(found[:found_count], .String_Blob)
	attributes_offset, attributes_length := section_of(found[:found_count], .Attributes)

	// A section that is cast must be a whole number of elements and land on
	// its element's alignment, or slice_data_cast would read past the end or
	// produce a misaligned pointer.
	if nodes_length % NODE_SIZE != 0 ||
	   operands_length % 4 != 0 ||
	   consts_length % 8 != 0 ||
	   table_length % 8 != 0 {
		return {}, .Truncated
	}
	if nodes_offset % 8 != 0 || operands_offset % 4 != 0 || consts_offset % 8 != 0 || table_offset % 4 != 0 {
		return {}, .Truncated
	}
	node_count := nodes_length / NODE_SIZE
	string_count := table_length / 8
	if attributes_length != 0 && attributes_length != node_count {
		return {}, .Invalid_Attributes
	}

	// One aligned buffer: the caller's when already aligned, a copy
	// otherwise. A copy is always ours, whatever the caller asked for.
	bytes := data
	settled_ownership := ownership
	copied := false
	if uintptr(raw_data(data)) % 8 != 0 {
		copy_allocation, allocation_error := mem.alloc_bytes(len(data), 8, allocator)
		if allocation_error != nil {
			return {}, .Truncated
		}
		copy(copy_allocation, data)
		bytes = copy_allocation
		settled_ownership = .Owned
		copied = true
	}
	// A failed load hands nothing back, so it must leave the caller exactly
	// as it found them: the copy is the only buffer load may free here,
	// however the caller meant to transfer ownership of theirs.
	defer if error != .None && copied {
		delete(bytes, allocator)
	}

	program = Program {
		bytes      = bytes,
		ownership  = settled_ownership,
		flags      = flags,
		root       = root,
		nodes      = mem.slice_data_cast([]Node, bytes[nodes_offset:nodes_offset + nodes_length]),
		operands   = mem.slice_data_cast([]u32, bytes[operands_offset:operands_offset + operands_length]),
		consts     = mem.slice_data_cast([]f64, bytes[consts_offset:consts_offset + consts_length]),
		attributes = bytes[attributes_offset:attributes_offset + attributes_length],
	}

	// The string table: every span must lie inside the blob. Offsets are
	// not required to be contiguous, only in-bounds.
	table := mem.slice_data_cast([]u32, bytes[table_offset:table_offset + table_length])
	blob := bytes[blob_offset:blob_offset + blob_length]
	string_table := make([]string, string_count, allocator)
	for index in 0 ..< string_count {
		offset := u64(table[2 * index])
		length := u64(table[2 * index + 1])
		if offset + length > u64(blob_length) {
			delete(string_table, allocator)
			program = {}
			return program, .Invalid_String
		}
		string_table[index] = string(blob[offset:offset + length])
	}
	program.strings = string_table

	// Structure and types. Untrusted bytes always pay for this, however
	// confidently their header claims to have been validated — and when
	// they carry an attributes section, what it claims must match what this
	// pass derives, so a forged attribute cannot buy a program anything.
	if trust == .Untrusted {
		derived := make([]u8, node_count, context.temp_allocator)
		defer delete(derived, context.temp_allocator)
		error = typecheck(program, derived)
		if error == .None && attributes_length != 0 {
			for attribute, index in program.attributes {
				if attribute != derived[index] {
					error = .Invalid_Attributes
					break
				}
			}
		}
		// Same posture for the capability bits: a program may not under-
		// declare what it needs and be handed an App that trusted the claim.
		if error == .None && (.Needs_Data in flags) != program_needs_data(program) {
			error = .Invalid_Capability
		}
		if error != .None {
			delete(string_table, allocator)
			program = {}
			return program, error
		}
	}
	return program, .None
}

// --- little-endian primitives ---

@(private = "file")
read_u16 :: proc(data: []byte, position: int) -> u16 {
	return u16(data[position]) | u16(data[position + 1]) << 8
}

@(private = "file")
read_u32 :: proc(data: []byte, position: int) -> u32 {
	return u32(data[position]) | u32(data[position + 1]) << 8 | u32(data[position + 2]) << 16 | u32(data[position + 3]) << 24
}

@(private = "file")
Writer :: struct {
	output:   []byte,
	position: int,
}

@(private = "file")
write_padding :: proc(writer: ^Writer, until: int) {
	for writer.position < until {
		write_u8(writer, 0)
	}
}

@(private = "file")
write_bytes :: proc(writer: ^Writer, bytes: []byte) {
	copy(writer.output[writer.position:], bytes)
	writer.position += len(bytes)
}

@(private = "file")
write_u8 :: proc(writer: ^Writer, value: u8) {
	writer.output[writer.position] = value
	writer.position += 1
}

@(private = "file")
write_u16 :: proc(writer: ^Writer, value: u16) {
	writer.output[writer.position] = u8(value)
	writer.output[writer.position + 1] = u8(value >> 8)
	writer.position += 2
}

@(private = "file")
write_u32 :: proc(writer: ^Writer, value: u32) {
	writer.output[writer.position] = u8(value)
	writer.output[writer.position + 1] = u8(value >> 8)
	writer.output[writer.position + 2] = u8(value >> 16)
	writer.output[writer.position + 3] = u8(value >> 24)
	writer.position += 4
}

@(private = "file")
write_u64 :: proc(writer: ^Writer, value: u64) {
	write_u32(writer, u32(value))
	write_u32(writer, u32(value >> 32))
}
