package dictionary

// The dictionary domain has no tasks of its own yet — only aliases: the
// type guard and the narrowed measuring and path-reading tasks. See
// schema/alias.odin for the mechanics.

import "../../schema"
import "../../engine"

aliases_dictionary := []schema.Alias {
	{
		name = "dictionary.is_dictionary",
		description = "Whether the value is a dictionary.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "dictionary"}},
	},
	{
		name = "dictionary.length",
		description = "The number of entries in the dictionary.",
		target = "value.length",
		narrow = {{field = "value", produces = {kind = .Dictionary}}},
	},
	{
		name = "dictionary.get",
		description = "Reads the value at a path inside the dictionary.",
		target = "value.get",
		narrow = {{field = "value", produces = {kind = .Dictionary}}},
	},
}
