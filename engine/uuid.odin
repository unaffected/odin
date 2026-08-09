package engine

// UUIDv7 (RFC 9562): 16 bytes — a 48-bit big-endian millisecond timestamp,
// four version bits, two variant bits, and random fill. Within one process,
// generation is strictly increasing (the spec's monotonic-counter method):
// when a call lands in the same millisecond as the last identifier — or the
// clock steps backward — the previous identifier's counter bits increment
// instead of drawing fresh randomness, so a burst of records sorts bytewise
// in creation order.

import "core:crypto"
import "core:sync"
import "core:time"

Uuid :: distinct [16]u8

@(private = "file")
uuid_guard: sync.Mutex

@(private = "file")
last_uuid: Uuid

generate_uuid :: proc() -> Uuid {
	sync.lock(&uuid_guard)
	defer sync.unlock(&uuid_guard)

	milliseconds := u64(time.to_unix_nanoseconds(time.now())) / 1_000_000

	id: Uuid
	crypto.rand_bytes(([]u8)(id[6:]))
	for index in 0 ..< 6 {
		id[index] = u8(milliseconds >> uint((5 - index) * 8))
	}
	id[6] = 0x70 | (id[6] & 0x0F)
	id[8] = 0x80 | (id[8] & 0x3F)

	if !uuid_greater(id, last_uuid) {
		id = uuid_increment(last_uuid)
	}

	last_uuid = id
	return id
}

@(private = "file")
uuid_greater :: proc(left, right: Uuid) -> bool {
	for index in 0 ..< 16 {
		if left[index] != right[index] {
			return left[index] > right[index]
		}
	}
	return false
}

// The previous identifier plus one, counting only the random bits: the 62-bit
// tail first, carrying into the 12 bits beside the version, and — on total
// overflow — into the timestamp itself.
@(private = "file")
uuid_increment :: proc(id: Uuid) -> Uuid {
	next := id

	for index := 15; index >= 9; index -= 1 {
		next[index] += 1
		if next[index] != 0 {
			return next
		}
	}

	tail := next[8] & 0x3F
	if tail != 0x3F {
		next[8] = 0x80 | (tail + 1)
		return next
	}
	next[8] = 0x80

	next[7] += 1
	if next[7] != 0 {
		return next
	}

	beside_version := next[6] & 0x0F
	if beside_version != 0x0F {
		next[6] = 0x70 | (beside_version + 1)
		return next
	}
	next[6] = 0x70

	stamp: u64
	for index in 0 ..< 6 {
		stamp = stamp << 8 | u64(next[index])
	}
	stamp += 1
	for index in 0 ..< 6 {
		next[index] = u8(stamp >> uint((5 - index) * 8))
	}
	return next
}
