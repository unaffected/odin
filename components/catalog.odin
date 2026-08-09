package components

// The component catalog. Every component the engine knows lives under this
// directory, one Odin package per domain, one file per component. A
// component file holds ONE Specification carrying everything about the
// component — id, name, description, input, output, its five lifecycle
// procs (each named <stage>_<domain>_<component> so no two components can
// ever collide), its purity, and its node layout:
//
//   validate_<domain>_<name>    its input rules, run at author time (pass one)
//   compile_<domain>_<name>     its emission rule, run on validated JSON (pass two)
//   typecheck_<domain>_<name>   its typing rule, run at load time
//   resolve_<domain>_<name>     its resolution rule, run by the machine
//   verify_<domain>_<name>      its output rule, run after every resolution
//
// Registration derives every engine table from the one list below: the
// machine's runtime catalog and reference layouts, and the blueprint
// package's specification catalog. Any program that imports this package —
// the compiler does, so the CLI and tests get it transitively — is fully
// registered before main runs.
//
// To add a component:
//   1. Add its Kind in machine/program.odin (composites skip this — their
//      compile emits an expansion of primitives and their id is .Invalid).
//   2. Create components/<domain>/<name>.odin with its Specification and
//      lifecycle procs. A new domain is a new directory.
//   3. Add the Specification to the list below. That is the whole
//      registration.
//   4. Impure? Give it a proc on Host (machine/host.odin) instead of
//      touching the outside world directly, and leave pure = false.

import "../blueprint"
import "../machine"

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
	for specification in specification_catalog {
		if specification.id == .Invalid {
			// A composite: it compiles away, so the machine never meets it.
			continue
		}
		machine.catalog[specification.id] = {
			typecheck = specification.typecheck,
			resolve   = specification.resolve,
			verify    = specification.verify,
			pure      = specification.pure,
		}
		machine.reference_layouts[specification.id] = specification.layout
	}
	blueprint.specifications = specification_catalog[:]
}

@(private)
specification_catalog := [?]blueprint.Specification {
	literal.specification_literal_noop,
	literal.specification_literal_null,
	literal.specification_literal_boolean,
	literal.specification_literal_number,
	literal.specification_literal_string,
	literal.specification_literal_array,
	literal.specification_literal_object,
	arithmetic.specification_arithmetic_sum,
	arithmetic.specification_arithmetic_product,
	arithmetic.specification_arithmetic_quotient,
	arithmetic.specification_arithmetic_remainder,
	guard.specification_guard_equals,
	guard.specification_guard_greater,
	guard.specification_guard_greater_or_equal,
	guard.specification_guard_less,
	guard.specification_guard_less_or_equal,
	guard.specification_guard_between,
	guard.specification_guard_between_or_equal,
	guard.specification_guard_is_null,
	guard.specification_guard_is_boolean,
	guard.specification_guard_is_number,
	guard.specification_guard_is_string,
	guard.specification_guard_is_array,
	guard.specification_guard_is_object,
	guard.specification_guard_is_any,
	guard.specification_guard_positive,
	guard.specification_guard_negative,
	guard.specification_guard_integer,
	guard.specification_guard_divisible,
	guard.specification_guard_contains,
	guard.specification_guard_starts_with,
	guard.specification_guard_ends_with,
	guard.specification_guard_matches,
	collection.specification_collection_length,
	collection.specification_collection_get,
	collection.specification_collection_reduce,
	logic.specification_logic_all,
	logic.specification_logic_some,
	logic.specification_logic_none,
	effect.specification_effect_log,
	effect.specification_effect_random,
	flow.specification_flow_sequence,
	flow.specification_flow_conditional,
	flow.specification_flow_guard,
	run_context.specification_context_get,
	run_context.specification_context_set,
	run_context.specification_context_exists,
	run_context.specification_context_type,
	text.specification_text_replace,
	codec.specification_codec_json_parse,
	codec.specification_codec_json_print,
	http.specification_http_request_send,
	http.specification_http_header_get,
	http.specification_http_header_set,
	http.specification_http_request_create,
	http.specification_http_request_get,
	http.specification_http_request_post,
	http.specification_http_request_put,
	http.specification_http_request_patch,
	http.specification_http_request_delete,
}
