package text

// Pure-regex validator aliases: each one binds text.matches's "pattern"
// field to a fixed, anchored expression and otherwise behaves exactly like
// text.matches (its one live input is "value"). See schema/alias.odin for
// the mechanics; see tasks/catalog.odin's register() for the
// registration-time check that every bound pattern here actually compiles
// under text.matches's own PATTERN_FLAGS (a programmer error at init if it
// doesn't — resolution never meets a pattern that fails to compile).
//
// hex_color's pattern escapes its leading `#` (`\#`) rather than writing
// it bare. core:text/regex's tokenizer treats an unescaped `#` outside
// parentheses as a comment marker unconditionally (see
// core/text/regex/tokenizer/tokenizer.odin, the `t.ch == '#' &&
// t.paren_depth == 0` branch) — not only under an "extended"/verbose
// flag — so a bare `#` silently swallows the rest of the pattern as a
// comment. Escaping it is the minimal fix; verified against both forms
// with a standalone regex.match harness before landing here.

import "../../schema"

aliases_validators := []schema.Alias {
	{
		name = "text.uuid",
		description = "Whether the text is a valid UUID (RFC 4122 variant/version nibbles).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$`}},
	},
	{
		name = "text.slug",
		description = "Whether the text is a valid slug (lowercase words separated by single hyphens).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[a-z0-9]+(-[a-z0-9]+)*$`}},
	},
	{
		name = "text.hex_color",
		description = "Whether the text is a valid 3- or 6-digit hex color, with a leading #.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^\#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$`}},
	},
	{
		name = "text.semantic_version",
		description = "Whether the text is a valid Semantic Versioning 2.0.0 version string.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$`}},
	},
	{
		name = "text.mac_address",
		description = "Whether the text is a valid MAC address (colon- or hyphen-separated hex octets).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$`}},
	},
	{
		name = "text.email",
		description = "Whether the text is a valid email address.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$`}},
	},
	{
		name = "text.tld",
		description = "Whether the text is a valid top-level domain label (letters only, at least two).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[A-Za-z]{2,}$`}},
	},
	{
		name = "text.ip_v4",
		description = "Whether the text is a valid IPv4 address.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$`}},
	},
	{
		name = "text.url",
		description = "Whether the text is a valid URL (a scheme, \"://\", and a non-empty rest).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[A-Za-z][A-Za-z0-9+.-]*://[^\s/?#]+[^\s]*$`}},
	},
	{
		name = "text.phone",
		description = "Whether the text has phone-number shape (digits, spaces, and ()+- punctuation, 7-20 characters).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^\+?[0-9 ().-]{7,20}$`}},
	},
	{
		name = "text.subdivision_code",
		description = "Whether the text has ISO 3166-2 subdivision-code shape (\"CC-SUB\"); does not check the code against real subdivision data.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[A-Z]{2}-[A-Z0-9]{1,3}$`}},
	},
	{
		name = "text.bic",
		description = "Whether the text has ISO 9362 Business Identifier Code shape.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[A-Za-z]{4}[A-Za-z]{2}[A-Za-z0-9]{2}([A-Za-z0-9]{3})?$`}},
	},
	{
		name = "text.roman_numeral",
		description = "Whether the text is a valid Roman numeral.",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$`}},
	},
	{
		name = "text.time",
		description = "Whether the text is a valid 24-hour time (\"HH:MM\" or \"HH:MM:SS\").",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$`}},
	},
	{
		name = "text.yes",
		description = "Whether the text is an affirmative word (\"y\", \"Y\", \"yes\", ...).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[Yy]([Ee][Ss])?$`}},
	},
	{
		name = "text.no",
		description = "Whether the text is a negative word (\"n\", \"N\", \"no\", ...).",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^[Nn]([Oo])?$`}},
	},
	{
		name = "text.ip_cidr",
		description = "Whether the text is a valid IPv4 address in CIDR notation (\"a.b.c.d/nn\").",
		target = "text.matches",
		bindings = {{field = "pattern", value = `^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])/([0-9]|[12][0-9]|3[0-2])$`}},
	},
}
