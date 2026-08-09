package number

// Aliases for the number domain: the numeric type guard, the parity guard,
// and the deliberate three-hop chain that proves alias erasure end to end
// (number.whole -> number.is_number -> value.is_type). See
// schema/alias.odin for the mechanics.

import "../../schema"

aliases_number := []schema.Alias {
	{
		name = "number.is_number",
		description = "Whether the value is a number.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "number"}},
	},
	// number.whole — three hops for the golden erasure guarantee:
	// number.whole -> number.is_number -> value.is_type. Declared
	// permanently — it is also a real product name.
	{name = "number.whole", description = "Whether the value is a number.", target = "number.is_number"},
	{
		name = "number.even",
		description = "Whether the number is evenly divisible by two.",
		target = "number.multiple_of",
		bindings = {{field = "divisor", value = f64(2)}},
	},
}
