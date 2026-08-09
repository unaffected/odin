package value

// Aliases for the value domain: the two per-kind guards that have no home
// domain of their own (null and toggle values are not owned by any other
// module). See schema/alias.odin for the mechanics.

import "../../schema"

aliases_value := []schema.Alias {
	{
		name = "value.is_null",
		description = "Whether the value is null.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "null"}},
	},
	{
		name = "value.is_toggle",
		description = "Whether the value is a toggle.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "toggle"}},
	},
}
