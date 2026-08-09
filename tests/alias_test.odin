package tests

import "core:slice"
import "core:strings"
import "core:testing"

import "../compiler"
import "../engine"

// An alias validates with its own (narrowed) surface: bound fields are
// unknown fields on the alias.
@(test)
test_alias_rejects_bound_field :: proc(t: ^testing.T) {
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number",
		"value": {"type": "value.number", "value": 1},
		"kind": "text"
	}`))
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok)
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, "number.is_number") && strings.contains(problem.message, "kind") {
			found = true
		}
	}
	testing.expect(t, found)
	_ = program
}

// Golden rule: an alias chain compiles byte-identical to the hand-written
// primitive equivalent.
@(test)
test_alias_encodes_byte_identical :: proc(t: ^testing.T) {
	aliased, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&aliased)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(aliased.bytes, direct.bytes))
}

// The golden erasure guarantee, three hops deep: number.whole aliases
// number.is_number, which aliases value.is_type. All three compile
// byte-identical.
@(test)
test_three_hop_alias_chain_byte_identical :: proc(t: ^testing.T) {
	chained, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.whole", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&chained)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(chained.bytes, direct.bytes))
}
