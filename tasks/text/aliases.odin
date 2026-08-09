package text

// Aliases for the text domain: the type guard and the narrowed measuring
// task. See schema/alias.odin for the mechanics.

import "../../schema"
import "../../engine"

aliases_text := []schema.Alias {
	{
		name = "text.is_text",
		description = "Whether the value is text.",
		target = "value.is_type",
		bindings = {{field = "kind", value = "text"}},
	},
	{
		name = "text.length",
		description = "The length of text.",
		target = "value.length",
		narrow = {{field = "value", produces = {kind = .Text}}},
	},
}
