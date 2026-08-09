package machine

// The binary program format (.rp): encode writes it, load reads and
// typechecks it. Layout, all integers little-endian:
//
//   [0..4)   magic "RTHL"
//   [4..6)   format version u16
//   [6..8)   reserved u16
//   [8..12)  root node index u32
//   [12..16) node count u32
//   [16..20) child pool count u32
//   [20..24) string count u32
//   then     node records: kind u8, a u32, b u32, c u32, value f64 (21 bytes)
//   then     child pool: u32 each
//   then     strings: u32 byte length + UTF-8 bytes each

import "core:strings"

MAGIC :: [4]u8{'R', 'T', 'H', 'L'}
FORMAT_VERSION: u16 : 2

@(private)
NODE_ENCODED_SIZE :: 21

encode :: proc(program: Program, allocator := context.allocator) -> []byte {
	output := make([dynamic]u8, 0, 24 + len(program.nodes) * NODE_ENCODED_SIZE, allocator)

	append(&output, MAGIC[0], MAGIC[1], MAGIC[2], MAGIC[3])
	write_u16(&output, FORMAT_VERSION)
	write_u16(&output, 0)
	write_u32(&output, program.root)
	write_u32(&output, u32(len(program.nodes)))
	write_u32(&output, u32(len(program.children)))
	write_u32(&output, u32(len(program.strings)))

	for node in program.nodes {
		append(&output, u8(node.kind))
		write_u32(&output, node.a)
		write_u32(&output, node.b)
		write_u32(&output, node.c)
		write_u64(&output, transmute(u64)node.value)
	}
	for child in program.children {
		write_u32(&output, child)
	}
	for text in program.strings {
		write_u32(&output, u32(len(text)))
		append(&output, text)
	}

	return output[:]
}

// load decodes and typechecks a program from untrusted bytes. On any error
// the returned program is empty and nothing is leaked.
load :: proc(data: []byte, allocator := context.allocator) -> (program: Program, error: Load_Error) {
	nodes: []Node
	children: []u32
	string_table: []string
	defer if error != .None {
		for text in string_table {
			delete(text, allocator)
		}
		delete(string_table, allocator)
		delete(nodes, allocator)
		delete(children, allocator)
	}

	reader := Reader{data = data, ok = true}

	magic := read_bytes(&reader, 4)
	if !reader.ok {
		return {}, .Truncated
	}
	if magic[0] != MAGIC[0] || magic[1] != MAGIC[1] || magic[2] != MAGIC[2] || magic[3] != MAGIC[3] {
		return {}, .Bad_Magic
	}

	version := read_u16(&reader)
	_ = read_u16(&reader)
	root := read_u32(&reader)
	node_count := read_u32(&reader)
	child_count := read_u32(&reader)
	string_count := read_u32(&reader)
	if !reader.ok {
		return {}, .Truncated
	}
	if version != FORMAT_VERSION {
		return {}, .Bad_Version
	}

	// Reject absurd counts before allocating anything.
	remaining := len(data) - reader.position
	if int(node_count) * NODE_ENCODED_SIZE > remaining ||
	   int(child_count) * 4 > remaining ||
	   int(string_count) * 4 > remaining {
		return {}, .Truncated
	}

	nodes = make([]Node, node_count, allocator)
	for index in 0 ..< node_count {
		kind_byte := read_u8(&reader)
		a := read_u32(&reader)
		b := read_u32(&reader)
		c := read_u32(&reader)
		value_bits := read_u64(&reader)
		if !reader.ok {
			return {}, .Truncated
		}
		if kind_byte > u8(max(Kind)) {
			return {}, .Invalid_Kind
		}
		nodes[index] = {
			kind  = Kind(kind_byte),
			a     = a,
			b     = b,
			c     = c,
			value = transmute(f64)value_bits,
		}
	}

	children = make([]u32, child_count, allocator)
	for index in 0 ..< child_count {
		children[index] = read_u32(&reader)
	}

	string_table = make([]string, string_count, allocator)
	for index in 0 ..< string_count {
		length := read_u32(&reader)
		bytes := read_bytes(&reader, int(length))
		if !reader.ok {
			return {}, .Truncated
		}
		string_table[index] = strings.clone(string(bytes), allocator)
	}

	if !reader.ok {
		return {}, .Truncated
	}
	if reader.position != len(reader.data) {
		return {}, .Trailing_Data
	}

	program = Program {
		root     = root,
		nodes    = nodes,
		children = children,
		strings  = string_table,
	}

	error = typecheck(program)
	if error != .None {
		program = {}
		return
	}
	return program, .None
}

// --- little-endian primitives ---

@(private)
Reader :: struct {
	data:     []byte,
	position: int,
	ok:       bool,
}

@(private)
read_bytes :: proc(reader: ^Reader, count: int) -> []byte {
	if count < 0 || reader.position + count > len(reader.data) {
		reader.ok = false
		return nil
	}
	bytes := reader.data[reader.position:reader.position + count]
	reader.position += count
	return bytes
}

@(private)
read_u8 :: proc(reader: ^Reader) -> u8 {
	bytes := read_bytes(reader, 1)
	return reader.ok ? bytes[0] : 0
}

@(private)
read_u16 :: proc(reader: ^Reader) -> u16 {
	bytes := read_bytes(reader, 2)
	if !reader.ok {
		return 0
	}
	return u16(bytes[0]) | u16(bytes[1]) << 8
}

@(private)
read_u32 :: proc(reader: ^Reader) -> u32 {
	bytes := read_bytes(reader, 4)
	if !reader.ok {
		return 0
	}
	return u32(bytes[0]) | u32(bytes[1]) << 8 | u32(bytes[2]) << 16 | u32(bytes[3]) << 24
}

@(private)
read_u64 :: proc(reader: ^Reader) -> u64 {
	low := read_u32(reader)
	high := read_u32(reader)
	return u64(low) | u64(high) << 32
}

@(private)
write_u16 :: proc(output: ^[dynamic]u8, value: u16) {
	append(output, u8(value), u8(value >> 8))
}

@(private)
write_u32 :: proc(output: ^[dynamic]u8, value: u32) {
	append(output, u8(value), u8(value >> 8), u8(value >> 16), u8(value >> 24))
}

@(private)
write_u64 :: proc(output: ^[dynamic]u8, value: u64) {
	write_u32(output, u32(value))
	write_u32(output, u32(value >> 32))
}
