package engine

// The binary program format (.rp), version 5: encode writes it, load reads
// and typechecks it. Sectioned pools, zero-copy on load: nodes, operands,
// and consts are casts straight into the buffer; strings are one small
// slice allocation pointing into the blob. Layout, all integers
// little-endian:
//
//   header (32 B)
//     [0..4)   magic "RTHL"
//     [4..6)   format version u16 = 5
//     [6..8)   flags u16 (reserved, 0)
//     [8..12)  root node index u32
//     [12..16) node count u32
//     [16..20) operand count u32
//     [20..24) const count u32
//     [24..28) string count u32
//     [28..32) blob byte length u32
//
//   nodes     8 B each: kind u8 | flags u8 | count u16 | first u32
//   operands  u32 each, tagged in the top 2 bits (see Operand_Tag)
//   pad       0-4 zero bytes, so the consts section is 8-byte aligned
//   consts    f64 each, deduplicated at encode time
//   strings   (offset u32, length u32) each, then the UTF-8 blob
//
// The buffer a program is loaded from must be 8-byte aligned; load copies
// into an aligned allocation when handed an unaligned buffer (still at
// most one copy total).

import "core:mem"

MAGIC :: [4]u8{'R', 'T', 'H', 'L'}
FORMAT_VERSION: u16 : 5

@(private = "file")
HEADER_SIZE :: 32

@(private = "file")
NODE_SIZE :: 8

// The encoded byte size of a program's sections, header included.
@(private = "file")
encoded_size :: proc(program: Program) -> int {
	size := HEADER_SIZE + len(program.nodes) * NODE_SIZE + len(program.operands) * 4
	size += consts_padding(size)
	size += len(program.consts) * 8
	size += len(program.strings) * 8
	for text in program.strings {
		size += len(text)
	}
	return size
}

// Zero bytes needed after the operand section so consts land 8-aligned.
@(private = "file")
consts_padding :: proc(position: int) -> int {
	return (8 - position % 8) % 8
}

// encode writes a program's sections into one 8-aligned buffer. It refuses
// to emit an invalid program: the same typecheck load performs must pass
// first, so a stored program is valid by construction (authoring-side
// guarantee). On refusal the result is nil and error says why.
encode :: proc(program: Program, allocator := context.allocator) -> (binary: []byte, error: Load_Error) {
	error = typecheck(program)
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

	output, allocation_error := mem.alloc_bytes(encoded_size(program), 8, allocator)
	if allocation_error != nil {
		return nil, .Truncated
	}

	magic := MAGIC
	writer := Writer{output = output}
	write_bytes(&writer, magic[:])
	write_u16(&writer, FORMAT_VERSION)
	write_u16(&writer, 0)
	write_u32(&writer, program.root)
	write_u32(&writer, u32(len(program.nodes)))
	write_u32(&writer, u32(len(program.operands)))
	write_u32(&writer, u32(len(program.consts)))
	write_u32(&writer, u32(len(program.strings)))
	write_u32(&writer, u32(blob_length))

	for node in program.nodes {
		write_u8(&writer, u8(node.kind))
		write_u8(&writer, node.flags)
		write_u16(&writer, node.count)
		write_u32(&writer, node.first)
	}
	for operand in program.operands {
		write_u32(&writer, operand)
	}
	padding := consts_padding(writer.position)
	for _ in 0 ..< padding {
		write_u8(&writer, 0)
	}
	for constant in program.consts {
		write_u64(&writer, transmute(u64)constant)
	}
	offset: u32 = 0
	for text in program.strings {
		write_u32(&writer, offset)
		write_u32(&writer, u32(len(text)))
		offset += u32(len(text))
	}
	for text in program.strings {
		write_bytes(&writer, transmute([]byte)text)
	}
	assert(writer.position == len(output), "encode wrote a different size than it measured")

	return output, .None
}

// load decodes and typechecks a program from untrusted bytes. On success
// the program owns its backing buffer: the caller's `data` itself when it
// is 8-byte aligned (hand ownership over; destroy will free it), or an
// aligned copy otherwise (the caller keeps `data`). On any error the
// returned program is empty and nothing is leaked.
load :: proc(data: []byte, allocator := context.allocator) -> (program: Program, error: Load_Error) {
	if len(data) < HEADER_SIZE {
		return {}, .Truncated
	}
	if data[0] != MAGIC[0] || data[1] != MAGIC[1] || data[2] != MAGIC[2] || data[3] != MAGIC[3] {
		return {}, .Bad_Magic
	}
	if read_u16(data, 4) != FORMAT_VERSION {
		return {}, .Bad_Version
	}
	root := read_u32(data, 8)
	node_count := read_u32(data, 12)
	operand_count := read_u32(data, 16)
	const_count := read_u32(data, 20)
	string_count := read_u32(data, 24)
	blob_length := read_u32(data, 28)

	// The declared sections must sum exactly to the buffer length. Every
	// count is bounds-checked in u64 before any of it is trusted.
	nodes_end := u64(HEADER_SIZE) + u64(node_count) * NODE_SIZE
	operands_end := nodes_end + u64(operand_count) * 4
	consts_start := operands_end + u64(consts_padding(int(operands_end % 8)))
	consts_end := consts_start + u64(const_count) * 8
	table_end := consts_end + u64(string_count) * 8
	total := table_end + u64(blob_length)
	if total != u64(len(data)) {
		return {}, .Truncated
	}

	// One aligned, owned buffer: the caller's when already aligned, a copy
	// otherwise.
	bytes := data
	copied := false
	if uintptr(raw_data(data)) % 8 != 0 {
		copy_allocation, allocation_error := mem.alloc_bytes(len(data), 8, allocator)
		if allocation_error != nil {
			return {}, .Truncated
		}
		copy(copy_allocation, data)
		bytes = copy_allocation
		copied = true
	}
	defer if error != .None && copied {
		delete(bytes, allocator)
	}

	program = Program {
		bytes    = bytes,
		root     = root,
		nodes    = mem.slice_data_cast([]Node, bytes[HEADER_SIZE:nodes_end]),
		operands = mem.slice_data_cast([]u32, bytes[nodes_end:operands_end]),
		consts   = mem.slice_data_cast([]f64, bytes[consts_start:consts_end]),
	}

	// The string table: every span must lie inside the blob. Offsets are
	// not required to be contiguous, only in-bounds.
	table := mem.slice_data_cast([]u32, bytes[consts_end:table_end])
	blob := bytes[table_end:]
	string_table := make([]string, string_count, allocator)
	for index in 0 ..< int(string_count) {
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

	// Structure and types, even for programs a compiler verified before
	// storing: corrupt bytes fail closed.
	error = typecheck(program)
	if error != .None {
		delete(string_table, allocator)
		program = {}
		return program, error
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
