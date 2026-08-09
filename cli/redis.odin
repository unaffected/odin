package main

// Minimal RESP client — just enough to SET and GET compiled program bytes
// against Redis or Dragonfly. One connection per command; no pooling, no
// authentication. The bytes stored are exactly the bytes executed: a fetched
// program goes straight into engine.load with no transformation.

import "core:fmt"
import "core:net"
import "core:os"
import "core:strconv"
import "core:strings"

// RUTHLESS_REDIS overrides where programs are saved and fetched.
@(private = "file")
redis_address :: proc() -> string {
	address := os.get_env_alloc("RUTHLESS_REDIS", context.allocator)
	if address == "" {
		address = "127.0.0.1:6379"
	}
	return address
}

@(private = "file")
redis_connect :: proc() -> net.TCP_Socket {
	address := redis_address()
	socket, dial_error := net.dial_tcp_from_hostname_and_port_string(address)
	if dial_error != nil {
		fmt.eprintfln("error: cannot reach redis at %s: %v", address, dial_error)
		os.exit(1)
	}
	return socket
}

@(private = "file")
send_everything :: proc(socket: net.TCP_Socket, data: []byte) {
	sent := 0
	for sent < len(data) {
		written, send_error := net.send_tcp(socket, data[sent:])
		if send_error != nil {
			fmt.eprintfln("error: redis send failed: %v", send_error)
			os.exit(1)
		}
		sent += written
	}
}

// A command is a RESP array of bulk strings: *<count>, then $<length> + bytes
// per argument. Binary-safe, so program bytes pass through untouched.
@(private = "file")
encode_command :: proc(parts: [][]byte) -> []byte {
	builder := strings.builder_make()
	fmt.sbprintf(&builder, "*%d\r\n", len(parts))
	for part in parts {
		fmt.sbprintf(&builder, "$%d\r\n", len(part))
		strings.write_bytes(&builder, part)
		strings.write_string(&builder, "\r\n")
	}
	return transmute([]byte)strings.to_string(builder)
}

// Accumulates the reply as it arrives; read_reply_line and read_exactly
// consume from the front and refill from the socket on demand.
@(private = "file")
Redis_Reader :: struct {
	socket:   net.TCP_Socket,
	buffer:   [dynamic]byte,
	position: int,
}

@(private = "file")
refill :: proc(reader: ^Redis_Reader) {
	chunk: [4096]byte
	count, receive_error := net.recv_tcp(reader.socket, chunk[:])
	if receive_error != nil || count == 0 {
		fmt.eprintfln("error: redis connection closed mid-reply: %v", receive_error)
		os.exit(1)
	}
	append(&reader.buffer, ..chunk[:count])
}

@(private = "file")
read_reply_line :: proc(reader: ^Redis_Reader) -> string {
	for {
		for index := reader.position; index + 1 < len(reader.buffer); index += 1 {
			if reader.buffer[index] == '\r' && reader.buffer[index + 1] == '\n' {
				line := string(reader.buffer[reader.position:index])
				reader.position = index + 2
				return line
			}
		}
		refill(reader)
	}
}

@(private = "file")
read_exactly :: proc(reader: ^Redis_Reader, count: int) -> []byte {
	for len(reader.buffer) - reader.position < count {
		refill(reader)
	}
	data := reader.buffer[reader.position:reader.position + count]
	reader.position += count
	return data
}

save_program_to_redis :: proc(key: string, program_bytes: []byte) {
	socket := redis_connect()
	defer net.close(socket)

	set_command := "SET"
	request := encode_command([][]byte{transmute([]byte)set_command, transmute([]byte)key, program_bytes})
	send_everything(socket, request)

	reader := Redis_Reader {
		socket = socket,
	}
	reply := read_reply_line(&reader)
	if reply != "+OK" {
		fmt.eprintfln("error: redis SET failed: %s", reply)
		os.exit(1)
	}
}

fetch_program_from_redis :: proc(key: string) -> []byte {
	socket := redis_connect()
	defer net.close(socket)

	get_command := "GET"
	request := encode_command([][]byte{transmute([]byte)get_command, transmute([]byte)key})
	send_everything(socket, request)

	reader := Redis_Reader {
		socket = socket,
	}
	reply := read_reply_line(&reader)
	if !strings.has_prefix(reply, "$") {
		fmt.eprintfln("error: unexpected redis reply: %s", reply)
		os.exit(1)
	}
	length, parsed := strconv.parse_int(reply[1:])
	if !parsed || length < 0 {
		fmt.eprintfln("error: no program named %q in redis at %s", key, redis_address())
		os.exit(1)
	}
	return read_exactly(&reader, length)
}
