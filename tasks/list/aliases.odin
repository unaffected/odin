package list

// Aliases for the list domain: the type guard and the narrowed measuring
// and path-reading tasks. See schema/alias.odin for the mechanics.

import "../../schema"
import "../../engine"

aliases_list := []schema.Alias {
	{
		name = "list.is_list",
		description = "Whether the value is a list.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "list"}},
	},
	{
		name = "list.length",
		description = "The number of elements in the list.",
		target = "value.length",
		narrow = {{field = "value", produces = {kind = .List}}},
	},
	{
		name = "list.get",
		description = "Reads the value at a path inside the list.",
		target = "value.get",
		narrow = {{field = "value", produces = {kind = .List}}},
	},
}
