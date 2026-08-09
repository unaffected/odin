package tests

// UUIDv7 (RFC 9562): 16 bytes — 48-bit big-endian millisecond timestamp,
// version 7, IETF variant — and strictly increasing within a process, so a
// burst of inserts sorts bytewise in creation order.

import "core:testing"
import "core:time"

import "../engine"

@(private = "file")
uuid_less :: proc(left, right: engine.Uuid) -> bool {
	for index in 0 ..< 16 {
		if left[index] != right[index] {
			return left[index] < right[index]
		}
	}
	return false
}

@(test)
uuid_has_version_7_and_ietf_variant :: proc(test: ^testing.T) {
	id := engine.generate_uuid()
	testing.expect_value(test, id[6] >> 4, u8(7))
	testing.expect_value(test, id[8] >> 6, u8(2))
}

@(test)
uuid_timestamp_is_current_milliseconds :: proc(test: ^testing.T) {
	before := time.to_unix_nanoseconds(time.now()) / 1_000_000
	id := engine.generate_uuid()
	after := time.to_unix_nanoseconds(time.now()) / 1_000_000

	stamp: i64
	for index in 0 ..< 6 {
		stamp = stamp << 8 | i64(id[index])
	}

	testing.expectf(
		test,
		stamp >= before && stamp <= after,
		"timestamp %d outside generation window [%d, %d]",
		stamp,
		before,
		after,
	)
}

@(test)
uuid_burst_is_strictly_increasing :: proc(test: ^testing.T) {
	previous := engine.generate_uuid()
	for _ in 0 ..< 10_000 {
		next := engine.generate_uuid()
		if !testing.expect(test, uuid_less(previous, next), "burst produced a non-increasing identifier") {
			return
		}
		previous = next
	}
}

@(test)
uuid_formats_and_parses_canonically :: proc(test: ^testing.T) {
	id := engine.generate_uuid()
	text := engine.format_uuid(id, context.temp_allocator)
	testing.expect_value(test, len(text), 36)
	testing.expect_value(test, text[8], u8('-'))
	testing.expect_value(test, text[13], u8('-'))
	testing.expect_value(test, text[18], u8('-'))
	testing.expect_value(test, text[23], u8('-'))

	parsed, parsed_ok := engine.parse_uuid(text)
	testing.expect(test, parsed_ok, "canonical text failed to parse")
	testing.expect_value(test, parsed, id)

	_, garbage_ok := engine.parse_uuid("not-a-uuid")
	testing.expect(test, !garbage_ok, "garbage parsed as a uuid")
	_, short_ok := engine.parse_uuid("0198c0de-0000-7000-8000-00000000000")
	testing.expect(test, !short_ok, "truncated text parsed as a uuid")
}

@(test)
uuid_distinct_across_generations :: proc(test: ^testing.T) {
	seen := make(map[engine.Uuid]bool, 1_000)
	defer delete(seen)

	for _ in 0 ..< 1_000 {
		id := engine.generate_uuid()
		testing.expect(test, !seen[id], "duplicate identifier generated")
		seen[id] = true
	}
}
