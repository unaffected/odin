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
	{
		name = "text.alpha",
		description = "Whether the text is entirely alphabetic.",
		target = "text.charset",
		bindings = {{field = "class", value = "alpha"}},
	},
	{
		name = "text.alphanumeric",
		description = "Whether the text is entirely alphanumeric.",
		target = "text.charset",
		bindings = {{field = "class", value = "alphanumeric"}},
	},
	{
		name = "text.digit",
		description = "Whether the text is entirely digits.",
		target = "text.charset",
		bindings = {{field = "class", value = "digit"}},
	},
	{
		name = "text.hexadecimal",
		description = "Whether the text is entirely hexadecimal digits.",
		target = "text.charset",
		bindings = {{field = "class", value = "hex"}},
	},
	{
		name = "text.base64",
		description = "Whether the text is valid base64.",
		target = "text.charset",
		bindings = {{field = "class", value = "base64"}},
	},
	{
		name = "text.punctuation",
		description = "Whether the text is entirely punctuation.",
		target = "text.charset",
		bindings = {{field = "class", value = "punctuation"}},
	},
	{
		name = "text.whitespace",
		description = "Whether the text is entirely whitespace.",
		target = "text.charset",
		bindings = {{field = "class", value = "whitespace"}},
	},
	{
		name = "text.printable",
		description = "Whether the text is entirely printable.",
		target = "text.charset",
		bindings = {{field = "class", value = "printable"}},
	},
	{
		name = "text.vowel",
		description = "Whether the text is entirely vowels.",
		target = "text.charset",
		bindings = {{field = "class", value = "vowel"}},
	},
	{
		name = "text.consonant",
		description = "Whether the text is entirely consonants.",
		target = "text.charset",
		bindings = {{field = "class", value = "consonant"}},
	},
	{
		name = "text.control",
		description = "Whether the text is entirely control characters (runes below 0x20 or 0x7F).",
		target = "text.charset",
		bindings = {{field = "class", value = "control"}},
	},
	{
		name = "text.graphical",
		description = "Whether the text is entirely graphical characters (printable, excluding space).",
		target = "text.charset",
		bindings = {{field = "class", value = "graphical"}},
	},
	{
		name = "text.lowercase",
		description = "Whether the text is entirely lowercase.",
		target = "text.casing",
		bindings = {{field = "casing", value = "lower"}},
	},
	{
		name = "text.uppercase",
		description = "Whether the text is entirely uppercase.",
		target = "text.casing",
		bindings = {{field = "casing", value = "upper"}},
	},
	{
		name = "text.title_case",
		description = "Whether the text is in title case.",
		target = "text.casing",
		bindings = {{field = "casing", value = "title"}},
	},
}
