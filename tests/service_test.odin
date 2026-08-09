package tests

// The service-backed validators: validate.service — one node, one
// resource, one host call, batched across every check the author grouped
// onto it — and the two host-backed predicates, validate.dns_resolves and
// validate.reachable. All three fail closed: a nil host proc, or ok = false
// from one that exists, is .Missing_Capability, never a silent pass.

import "core:testing"

import "../compiler"
import "../engine"

@(private = "file")
Service_Recording :: struct {
	calls:      int,
	checks_len: int,
}

// Fails whichever check targets the "team_id" field (the second of the
// three authored below) and passes every other check, in one call.
@(private = "file")
record_service :: proc(user: rawptr, resource: string, checks: []engine.Service_Check) -> (passed: []bool, ok: bool) {
	recording := (^Service_Recording)(user)
	recording.calls += 1
	recording.checks_len = len(checks)

	answers := make([]bool, len(checks), context.temp_allocator)
	for check, position in checks {
		answers[position] = check.field != "team_id"
	}
	return answers, true
}

// run_with_host_and_context is run_with_context (validate_test.odin) with
// the host made explicit, so these tests can hand it a recording mock or a
// deliberately incapable default_host() and still get the engine back to
// inspect its findings bag.
@(private = "file")
run_with_host_and_context :: proc(t: ^testing.T, source: string, host: engine.Host, location := #caller_location) -> (running: engine.Engine, program: engine.Program, result: engine.Value, error: engine.Run_Error) {
	compiled, report, ok := compiler.compile(transmute([]byte)source)
	testing.expectf(t, ok, "compile failed: %v", report.problems, loc = location)
	compiler.destroy_report(&report)
	if !ok {
		return
	}
	program = compiled

	run_context := engine.make_context()
	running = engine.Engine {
		program     = &program,
		host        = host,
		run_context = new_clone(run_context),
	}
	result, error = engine.run(&running)
	return
}

@(private = "file")
SERVICE_SOURCE :: `{
	"type": "validate.service",
	"resource": "users",
	"checks": [
		{"type": "value.dictionary", "entries": {
			"rule": {"type": "value.text", "value": "unique"},
			"field": {"type": "value.text", "value": "email"},
			"path": {"type": "value.text", "value": "email"},
			"value": {"type": "value.text", "value": "alice@example.com"}
		}},
		{"type": "value.dictionary", "entries": {
			"rule": {"type": "value.text", "value": "exists"},
			"field": {"type": "value.text", "value": "team_id"},
			"path": {"type": "value.text", "value": "team_id"},
			"value": {"type": "value.number", "value": 7}
		}},
		{"type": "value.dictionary", "entries": {
			"rule": {"type": "value.text", "value": "references"},
			"field": {"type": "value.text", "value": "owner"},
			"path": {"type": "value.text", "value": "owner"},
			"value": {"type": "value.text", "value": "u123"},
			"parameters": {"type": "value.dictionary", "entries": {
				"resource": {"type": "value.text", "value": "users"},
				"field": {"type": "value.text", "value": "id"}
			}}
		}}
	]
}`

@(test)
test_service_batches_one_call_per_resource :: proc(t: ^testing.T) {
	recording: Service_Recording
	host := engine.Host {
		user    = &recording,
		service = record_service,
	}
	running, program, result, error := run_with_host_and_context(t, SERVICE_SOURCE, host)
	defer destroy_run(&running, &program)

	testing.expect_value(t, error, engine.Run_Error.None)
	testing.expect_value(t, recording.calls, 1)
	testing.expect_value(t, recording.checks_len, 3)
	testing.expect_value(t, result.(bool), false)
	testing.expect_value(t, len(running.findings), 1)
	testing.expect_value(t, running.findings[0].path, "team_id")
	testing.expect_value(t, running.findings[0].rule, "exists")
}

// A host that answers a batch of the wrong length: three checks in, two
// answers out. The engine cannot tell which answer belongs to which check,
// so the run is refused.
@(private = "file")
answer_short_batch :: proc(user: rawptr, resource: string, checks: []engine.Service_Check) -> (passed: []bool, ok: bool) {
	answers := make([]bool, len(checks) - 1, context.temp_allocator)
	for position in 0 ..< len(answers) {
		answers[position] = true
	}
	return answers, true
}

@(test)
test_service_fails_closed_on_a_mismatched_batch_length :: proc(t: ^testing.T) {
	// The third fail-closed branch (see tasks/validate/service.odin's
	// header and docs/resource-rules-contract.md): a broken host contract
	// is .Effect_Failed, and no finding is invented from the answers that
	// did arrive.
	host := engine.Host {
		service = answer_short_batch,
	}
	running, program, _, error := run_with_host_and_context(t, SERVICE_SOURCE, host)
	defer destroy_run(&running, &program)

	testing.expect_value(t, error, engine.Run_Error.Effect_Failed)
	testing.expect_value(t, len(running.findings), 0)
}

@(test)
test_service_fails_closed_without_capability :: proc(t: ^testing.T) {
	running, program, _, error := run_with_host_and_context(t, SERVICE_SOURCE, engine.default_host())
	defer destroy_run(&running, &program)

	testing.expect_value(t, error, engine.Run_Error.Missing_Capability)
	testing.expect_value(t, len(running.findings), 0)
}

@(private = "file")
Predicate_Recording :: struct {
	dns_calls:       int,
	reachable_calls: int,
}

@(private = "file")
record_dns_resolve :: proc(user: rawptr, domain: string) -> (resolved: bool, ok: bool) {
	recording := (^Predicate_Recording)(user)
	recording.dns_calls += 1
	return domain == "example.com", true
}

@(private = "file")
record_reachable :: proc(user: rawptr, url: string) -> (answered: bool, ok: bool) {
	recording := (^Predicate_Recording)(user)
	recording.reachable_calls += 1
	return url == "https://example.test/", true
}

@(test)
test_dns_and_reachable_predicates :: proc(t: ^testing.T) {
	recording: Predicate_Recording
	host := engine.Host {
		user        = &recording,
		dns_resolve = record_dns_resolve,
		reachable   = record_reachable,
	}

	resolves_source := `{"type": "validate.dns_resolves", "value": {"type": "value.text", "value": "example.com"}}`
	resolves_running, resolves_program, resolves_result, resolves_error := run_with_host_and_context(t, resolves_source, host)
	defer destroy_run(&resolves_running, &resolves_program)
	testing.expect_value(t, resolves_error, engine.Run_Error.None)
	testing.expect_value(t, resolves_result.(bool), true)
	testing.expect_value(t, recording.dns_calls, 1)

	unresolved_source := `{"type": "validate.dns_resolves", "value": {"type": "value.text", "value": "missing.invalid"}}`
	unresolved_running, unresolved_program, unresolved_result, unresolved_error := run_with_host_and_context(t, unresolved_source, host)
	defer destroy_run(&unresolved_running, &unresolved_program)
	testing.expect_value(t, unresolved_error, engine.Run_Error.None)
	testing.expect_value(t, unresolved_result.(bool), false)

	reachable_source := `{"type": "validate.reachable", "value": {"type": "value.text", "value": "https://example.test/"}}`
	reachable_running, reachable_program, reachable_result, reachable_error := run_with_host_and_context(t, reachable_source, host)
	defer destroy_run(&reachable_running, &reachable_program)
	testing.expect_value(t, reachable_error, engine.Run_Error.None)
	testing.expect_value(t, reachable_result.(bool), true)
	testing.expect_value(t, recording.reachable_calls, 1)

	unreachable_source := `{"type": "validate.reachable", "value": {"type": "value.text", "value": "https://example.test/gone"}}`
	unreachable_running, unreachable_program, unreachable_result, unreachable_error := run_with_host_and_context(t, unreachable_source, host)
	defer destroy_run(&unreachable_running, &unreachable_program)
	testing.expect_value(t, unreachable_error, engine.Run_Error.None)
	testing.expect_value(t, unreachable_result.(bool), false)

	dns_no_capability_running, dns_no_capability_program, _, dns_no_capability_error := run_with_host_and_context(t, resolves_source, engine.default_host())
	defer destroy_run(&dns_no_capability_running, &dns_no_capability_program)
	testing.expect_value(t, dns_no_capability_error, engine.Run_Error.Missing_Capability)

	reachable_no_capability_running, reachable_no_capability_program, _, reachable_no_capability_error := run_with_host_and_context(t, reachable_source, engine.default_host())
	defer destroy_run(&reachable_no_capability_running, &reachable_no_capability_program)
	testing.expect_value(t, reachable_no_capability_error, engine.Run_Error.Missing_Capability)
}
