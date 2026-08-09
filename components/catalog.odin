package components

// The component catalog. Every component the engine knows lives under this
// directory, one Odin package per domain, one file per component. A component
// file holds one declarative Specification — shaped like an MCP tool: id,
// name, description, input, output — and its five lifecycle procs, each
// named <stage>_<domain>_<component> so no two components can ever collide:
//
//   validate_<domain>_<name>    its input rules, run at author time (pass one)
//   compile_<domain>_<name>     its emission rule, run on validated JSON (pass two)
//   typecheck_<domain>_<name>   its typing rule, run at load time
//   resolve_<domain>_<name>     its resolution rule, run by the machine
//   verify_<domain>_<name>      its output rule, run after every resolution
//
// This registration proc hands both catalogs to the engine at program start:
// the runtime catalog to the machine, the specification catalog to the
// blueprint package. Any program that imports this package — the compiler
// does, so the CLI and tests get it transitively — is fully registered before
// main runs.
//
// To add a component:
//   1. Add its Kind in machine/program.odin.
//   2. Create components/<domain>/<name>.odin with its Specification and
//      five lifecycle procs. A new domain is a new directory.
//   3. Register it in both tables below. The runtime catalog is an
//      exhaustive enumerated array, so forgetting it is a compile error.
//   4. Impure? Give it a proc on Host (machine/host.odin) instead of
//      touching the outside world directly.

import "../blueprint"
import "../machine"

import "arithmetic"
import "collection"
import "effect"
import "flow"
import "guard"
import "literal"
import "logic"

@(init)
register :: proc "contextless" () {
	machine.catalog = runtime_catalog
	blueprint.specifications = specification_catalog[:]
}

@(private)
runtime_catalog := [machine.Kind]machine.Component_Runtime {
	.Invalid          = {},
	.Noop             = {literal.typecheck_literal_noop, literal.resolve_literal_noop, literal.verify_literal_noop, true},
	.Null             = {literal.typecheck_literal_null, literal.resolve_literal_null, literal.verify_literal_null, true},
	.Boolean          = {literal.typecheck_literal_boolean, literal.resolve_literal_boolean, literal.verify_literal_boolean, true},
	.Number           = {literal.typecheck_literal_number, literal.resolve_literal_number, literal.verify_literal_number, true},
	.String           = {literal.typecheck_literal_string, literal.resolve_literal_string, literal.verify_literal_string, true},
	.Array            = {literal.typecheck_literal_array, literal.resolve_literal_array, literal.verify_literal_array, true},
	.Object           = {literal.typecheck_literal_object, literal.resolve_literal_object, literal.verify_literal_object, true},
	.Sum              = {arithmetic.typecheck_arithmetic_sum, arithmetic.resolve_arithmetic_sum, arithmetic.verify_arithmetic_sum, true},
	.Product          = {arithmetic.typecheck_arithmetic_product, arithmetic.resolve_arithmetic_product, arithmetic.verify_arithmetic_product, true},
	.Quotient         = {arithmetic.typecheck_arithmetic_quotient, arithmetic.resolve_arithmetic_quotient, arithmetic.verify_arithmetic_quotient, true},
	.Remainder        = {arithmetic.typecheck_arithmetic_remainder, arithmetic.resolve_arithmetic_remainder, arithmetic.verify_arithmetic_remainder, true},
	.Equals           = {guard.typecheck_guard_equals, guard.resolve_guard_equals, guard.verify_guard_equals, true},
	.Greater          = {guard.typecheck_guard_greater, guard.resolve_guard_greater, guard.verify_guard_greater, true},
	.Greater_Or_Equal = {guard.typecheck_guard_greater_or_equal, guard.resolve_guard_greater_or_equal, guard.verify_guard_greater_or_equal, true},
	.Less             = {guard.typecheck_guard_less, guard.resolve_guard_less, guard.verify_guard_less, true},
	.Less_Or_Equal    = {guard.typecheck_guard_less_or_equal, guard.resolve_guard_less_or_equal, guard.verify_guard_less_or_equal, true},
	.Between          = {guard.typecheck_guard_between, guard.resolve_guard_between, guard.verify_guard_between, true},
	.Between_Or_Equal = {guard.typecheck_guard_between_or_equal, guard.resolve_guard_between_or_equal, guard.verify_guard_between_or_equal, true},
	.Is_Null          = {guard.typecheck_guard_is_null, guard.resolve_guard_is_null, guard.verify_guard_is_null, true},
	.Is_Boolean       = {guard.typecheck_guard_is_boolean, guard.resolve_guard_is_boolean, guard.verify_guard_is_boolean, true},
	.Is_Number        = {guard.typecheck_guard_is_number, guard.resolve_guard_is_number, guard.verify_guard_is_number, true},
	.Is_String        = {guard.typecheck_guard_is_string, guard.resolve_guard_is_string, guard.verify_guard_is_string, true},
	.Is_Array         = {guard.typecheck_guard_is_array, guard.resolve_guard_is_array, guard.verify_guard_is_array, true},
	.Is_Object        = {guard.typecheck_guard_is_object, guard.resolve_guard_is_object, guard.verify_guard_is_object, true},
	.Is_Any           = {guard.typecheck_guard_is_any, guard.resolve_guard_is_any, guard.verify_guard_is_any, true},
	.Positive         = {guard.typecheck_guard_positive, guard.resolve_guard_positive, guard.verify_guard_positive, true},
	.Negative         = {guard.typecheck_guard_negative, guard.resolve_guard_negative, guard.verify_guard_negative, true},
	.Integer          = {guard.typecheck_guard_integer, guard.resolve_guard_integer, guard.verify_guard_integer, true},
	.Divisible        = {guard.typecheck_guard_divisible, guard.resolve_guard_divisible, guard.verify_guard_divisible, true},
	.Contains         = {guard.typecheck_guard_contains, guard.resolve_guard_contains, guard.verify_guard_contains, true},
	.Starts_With      = {guard.typecheck_guard_starts_with, guard.resolve_guard_starts_with, guard.verify_guard_starts_with, true},
	.Ends_With        = {guard.typecheck_guard_ends_with, guard.resolve_guard_ends_with, guard.verify_guard_ends_with, true},
	.Matches          = {guard.typecheck_guard_matches, guard.resolve_guard_matches, guard.verify_guard_matches, true},
	.Length           = {collection.typecheck_collection_length, collection.resolve_collection_length, collection.verify_collection_length, true},
	.All              = {logic.typecheck_logic_all, logic.resolve_logic_all, logic.verify_logic_all, true},
	.Some             = {logic.typecheck_logic_some, logic.resolve_logic_some, logic.verify_logic_some, true},
	.None             = {logic.typecheck_logic_none, logic.resolve_logic_none, logic.verify_logic_none, true},
	.Log              = {effect.typecheck_effect_log, effect.resolve_effect_log, effect.verify_effect_log, false},
	.Sequence         = {flow.typecheck_flow_sequence, flow.resolve_flow_sequence, flow.verify_flow_sequence, true},
	.Conditional      = {flow.typecheck_flow_conditional, flow.resolve_flow_conditional, flow.verify_flow_conditional, true},
	.Guard            = {flow.typecheck_flow_guard, flow.resolve_flow_guard, flow.verify_flow_guard, true},
	.Random           = {effect.typecheck_effect_random, effect.resolve_effect_random, effect.verify_effect_random, false},
	.Context_Get      = {},
	.Context_Set      = {},
	.Context_Exists   = {},
	.Context_Type     = {},
	.Reduce           = {},
	.Get              = {},
	.Replace          = {},
	.Request_Send     = {},
	.Header_Get       = {},
	.Header_Set       = {},
	.Json_Parse       = {},
	.Json_Print       = {},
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
	logic.specification_logic_all,
	logic.specification_logic_some,
	logic.specification_logic_none,
	effect.specification_effect_log,
	effect.specification_effect_random,
	flow.specification_flow_sequence,
	flow.specification_flow_conditional,
	flow.specification_flow_guard,
}
