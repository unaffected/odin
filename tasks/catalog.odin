package tasks

// The task catalog. Every task the engine knows lives under this
// directory, one Odin package per domain, one file per task. A
// task file holds ONE Schema carrying everything about the
// task — id, name, description, input, output, its five lifecycle
// procs (each named <stage>_<domain>_<task> so no two tasks can
// ever collide) and its purity:
//
//   validate_<domain>_<name>    its input rules, run at author time (pass one)
//   compile_<domain>_<name>     its emission rule, run on validated JSON (pass two)
//   typecheck_<domain>_<name>   its typing rule, run at load time
//   resolve_<domain>_<name>     its resolution rule, run by the engine
//   verify_<domain>_<name>      its output rule, run after every resolution
//
// Registration derives every engine table from the one list below: the
// engine's runtime catalog and the schema
// package's schema catalog. Any program that imports this package —
// the compiler does, so the CLI and tests get it transitively — is fully
// registered before main runs.
//
// To add a task:
//   1. Add its Kind in engine/program.odin (composites skip this — their
//      compile emits an expansion of primitives and their id is .Invalid).
//   2. Create tasks/<domain>/<name>.odin with its Schema and
//      lifecycle procs. A new domain is a new directory.
//   3. Add the Schema to the list below. That is the whole
//      registration.
//   4. Impure? Give it a proc on App (engine/app.odin) instead of
//      touching the outside world directly, and leave pure = false.

import "base:runtime"
import "core:text/regex"

import "../schema"
import "../engine"

import "codec"
import run_context "context"
import "dictionary"
import "effect"
import "field"
import "flow"
import "index"
import "guard"
import "list"
import "logic"
import "number"
import "record"
import "request"
import "resource"
import "text"
import "validate"
import "value"

@(init)
register :: proc "contextless" () {
	for schema in schema_catalog {
		if schema.id == .Invalid {
			// A composite: it compiles away, so the engine never meets it.
			continue
		}
		engine.catalog[schema.id] = {
			typecheck = schema.typecheck,
			resolve   = schema.resolve,
			verify    = schema.verify,
			pure      = schema.pure,
		}
	}
	schema.schemas = schema_catalog[:]
	// resolve_aliases allocates (maps, dynamic arrays), which needs a
	// context; register must stay "contextless" to satisfy @(init), so a
	// real context is established locally just for this call.
	context = runtime.default_context()
	flattened_aliases := make([dynamic]schema.Alias)
	for list in alias_catalog_lists {
		append(&flattened_aliases, ..list)
	}
	schema.aliases = flattened_aliases[:]
	schema.resolve_aliases()
	verify_bound_patterns()
}

// Registration-time verification for the validator-catalog aliases that
// bind text.matches's "pattern" field to a literal regex (text.uuid,
// text.email, ...): compile every bound pattern with text.matches's own
// PATTERN_FLAGS and assert it succeeds. A bad bound pattern is a
// programmer error caught at init, not something an author can ever
// trigger — text.matches's own validate already re-checks any pattern an
// author writes directly, but a bound one is never authored, so nothing
// else exercises it before an alias node actually runs. Belt and
// suspenders: the fixture tests exercise these same patterns at run time
// too.
@(private)
verify_bound_patterns :: proc() {
	for _, resolved in schema.resolved_aliases {
		if resolved.concrete.id != .Matches {
			continue
		}
		for binding in resolved.bindings {
			if binding.field != "pattern" {
				continue
			}
			pattern, is_text := binding.value.(string)
			assert(is_text, "text.matches pattern binding must be text")
			expression, compile_error := regex.create(pattern, text.PATTERN_FLAGS, context.temp_allocator, context.temp_allocator)
			assert(compile_error == nil, "an alias bound an invalid regex pattern to text.matches")
			regex.destroy(expression, context.temp_allocator)
		}
	}
}

// Partial-application aliases: a task declared as another task with inputs
// pre-bound. One list per domain module, aggregated here.
@(private)
alias_catalog_lists := [][]schema.Alias {
	value.aliases_value,
	number.aliases_number,
	text.aliases_text,
	text.aliases_validators,
	list.aliases_list,
	dictionary.aliases_dictionary,
}

@(private)
schema_catalog := [?]schema.Schema {
	// value — literals, guards, and structural access over any value.
	value.schema_value_noop,
	value.schema_value_null,
	value.schema_value_toggle,
	value.schema_value_number,
	value.schema_value_text,
	value.schema_value_list,
	value.schema_value_dictionary,
	value.schema_value_is_type,
	value.schema_value_length,
	value.schema_value_get,
	value.schema_value_verify,
	value.schema_value_in_set,
	value.schema_value_empty,
	value.schema_value_not_empty,

	// number — arithmetic and numeric guards.
	number.schema_number_sum,
	number.schema_number_product,
	number.schema_number_quotient,
	number.schema_number_remainder,
	number.schema_number_positive,
	number.schema_number_negative,
	number.schema_number_integer,
	number.schema_number_multiple_of,
	number.schema_number_odd,
	number.schema_number_finite,
	number.schema_number_sign,
	number.schema_number_leap_year,

	// text — string guards and manipulation.
	text.schema_text_contains,
	text.schema_text_starts_with,
	text.schema_text_ends_with,
	text.schema_text_matches,
	text.schema_text_replace,
	text.schema_text_casing,
	text.schema_text_charset,
	text.schema_text_trimmed,
	text.schema_text_parse_date,
	text.schema_text_checksum,

	// text — validator catalog: breadth via composites over the kernels
	// above (the pure-regex aliases register through aliases_validators,
	// not here — a composite id == .Invalid, but an alias is data, not a
	// Schema, so it never appears in this list at all).
	text.schema_text_ip_v6,
	text.schema_text_ip,
	text.schema_text_domain,
	text.schema_text_credit_card,
	text.schema_text_iban,
	text.schema_text_isbn,
	text.schema_text_imei,
	text.schema_text_postal_code,
	text.schema_text_json,
	text.schema_text_country_code,
	text.schema_text_currency_code,
	text.schema_text_language_code,

	// text — national document numbers (Task 15b): digit-shape composites
	// over the checksum algorithms just above.
	text.schema_text_cpf,
	text.schema_text_cnpj,
	text.schema_text_bsn,
	text.schema_text_pesel,
	text.schema_text_nip,
	text.schema_text_nif,

	// text — validator catalog (Task 16): the alias/class gaps the
	// disposition table (docs/validator-dispositions.md) found and closed.
	text.schema_text_not_blank,

	// list — operations over the List value shape.
	list.schema_list_reduce,
	list.schema_list_map,
	list.schema_list_filter,
	list.schema_list_each,
	list.schema_list_sorted,
	list.schema_list_unique,
	list.schema_list_contains_all,
	list.schema_list_contains_any,

	// dictionary — reserved for the fixed module set (no tasks yet).

	// guard — comparisons over ordered values.
	guard.schema_guard_equal,
	guard.schema_guard_greater,
	guard.schema_guard_greater_or_equal,
	guard.schema_guard_less,
	guard.schema_guard_less_or_equal,
	guard.schema_guard_between,
	guard.schema_guard_between_or_equal,

	// logic — combinators over toggle tasks.
	logic.schema_logic_all,
	logic.schema_logic_some,
	logic.schema_logic_none,
	logic.schema_logic_not,

	// flow — control flow.
	flow.schema_flow_sequence,
	flow.schema_flow_conditional,
	flow.schema_flow_guard,

	// context — the run context and callback frames.
	run_context.schema_context_get,
	run_context.schema_context_set,
	run_context.schema_context_exists,
	run_context.schema_context_type,

	// request — building and sending HTTP messages.
	request.schema_request_send,
	request.schema_request_header_get,
	request.schema_request_header_set,
	request.schema_request_create,
	request.schema_request_get,
	request.schema_request_post,
	request.schema_request_put,
	request.schema_request_patch,
	request.schema_request_delete,

	// codec — encoding and decoding text.
	codec.schema_codec_json_parse,
	codec.schema_codec_json_print,

	// effect — impure app effects.
	effect.schema_effect_log,
	effect.schema_effect_random,

	// validate — findings from predicates.
	validate.schema_validate_rule,
	validate.schema_validate_field,
	validate.schema_validate_record,

	// validate — service-backed validators (Task 17): batched, app-backed,
	// fail-closed.
	validate.schema_validate_service,
	validate.schema_validate_dns_resolves,
	validate.schema_validate_reachable,

	// resource / field / record — user-defined data over the App's data
	// capability (docs/plans/2026-08-08-resource-field-record-data-components.md).
	resource.schema_resource_create,
	resource.schema_resource_get,
	resource.schema_resource_find,
	resource.schema_resource_update,
	resource.schema_resource_delete,
	field.schema_field_create,
	field.schema_field_get,
	field.schema_field_find,
	field.schema_field_update,
	field.schema_field_delete,
	index.schema_index_create,
	index.schema_index_delete,
	record.schema_record_create,
	record.schema_record_get,
	record.schema_record_find,
	record.schema_record_update,
	record.schema_record_delete,
	record.schema_record_count,
}
