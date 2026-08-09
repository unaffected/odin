package components

// The component catalog. Every component the engine knows lives under this
// directory, one Odin package per domain, one file per component. A
// component file holds ONE Schema carrying everything about the
// component — id, name, description, input, output, its five lifecycle
// procs (each named <stage>_<domain>_<component> so no two components can
// ever collide), its purity, and its node layout:
//
//   validate_<domain>_<name>    its input rules, run at author time (pass one)
//   compile_<domain>_<name>     its emission rule, run on validated JSON (pass two)
//   typecheck_<domain>_<name>   its typing rule, run at load time
//   resolve_<domain>_<name>     its resolution rule, run by the engine
//   verify_<domain>_<name>      its output rule, run after every resolution
//
// Registration derives every engine table from the one list below: the
// engine's runtime catalog and reference layouts, and the schema
// package's schema catalog. Any program that imports this package —
// the compiler does, so the CLI and tests get it transitively — is fully
// registered before main runs.
//
// To add a component:
//   1. Add its Kind in engine/program.odin (composites skip this — their
//      compile emits an expansion of primitives and their id is .Invalid).
//   2. Create components/<domain>/<name>.odin with its Schema and
//      lifecycle procs. A new domain is a new directory.
//   3. Add the Schema to the list below. That is the whole
//      registration.
//   4. Impure? Give it a proc on Host (engine/host.odin) instead of
//      touching the outside world directly, and leave pure = false.

import "../schema"
import "../engine"

import "arithmetic"
import "codec"
import "collection"
import "effect"
import "flow"
import "guard"
import "http"
import "literal"
import "logic"
import run_context "context"
import "text"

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
		engine.reference_layouts[schema.id] = schema.layout
	}
	schema.schemas = schema_catalog[:]
}

@(private)
schema_catalog := [?]schema.Schema {
	literal.schema_literal_noop,
	literal.schema_literal_null,
	literal.schema_literal_boolean,
	literal.schema_literal_number,
	literal.schema_literal_string,
	literal.schema_literal_array,
	literal.schema_literal_object,
	arithmetic.schema_arithmetic_sum,
	arithmetic.schema_arithmetic_product,
	arithmetic.schema_arithmetic_quotient,
	arithmetic.schema_arithmetic_remainder,
	guard.schema_guard_equals,
	guard.schema_guard_greater,
	guard.schema_guard_greater_or_equal,
	guard.schema_guard_less,
	guard.schema_guard_less_or_equal,
	guard.schema_guard_between,
	guard.schema_guard_between_or_equal,
	guard.schema_guard_is_null,
	guard.schema_guard_is_boolean,
	guard.schema_guard_is_number,
	guard.schema_guard_is_string,
	guard.schema_guard_is_array,
	guard.schema_guard_is_object,
	guard.schema_guard_is_any,
	guard.schema_guard_positive,
	guard.schema_guard_negative,
	guard.schema_guard_integer,
	guard.schema_guard_divisible,
	guard.schema_guard_contains,
	guard.schema_guard_starts_with,
	guard.schema_guard_ends_with,
	guard.schema_guard_matches,
	collection.schema_collection_length,
	collection.schema_collection_get,
	collection.schema_collection_reduce,
	logic.schema_logic_all,
	logic.schema_logic_some,
	logic.schema_logic_none,
	effect.schema_effect_log,
	effect.schema_effect_random,
	flow.schema_flow_sequence,
	flow.schema_flow_conditional,
	flow.schema_flow_guard,
	run_context.schema_context_get,
	run_context.schema_context_set,
	run_context.schema_context_exists,
	run_context.schema_context_type,
	text.schema_text_replace,
	codec.schema_codec_json_parse,
	codec.schema_codec_json_print,
	http.schema_http_request_send,
	http.schema_http_header_get,
	http.schema_http_header_set,
	http.schema_http_request_create,
	http.schema_http_request_get,
	http.schema_http_request_post,
	http.schema_http_request_put,
	http.schema_http_request_patch,
	http.schema_http_request_delete,
}
