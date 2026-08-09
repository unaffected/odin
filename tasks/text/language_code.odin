package text

// language_code — value: text task — outputs a toggle: is the text one
// of the 184 ISO 639-1 two-letter language codes? A composite:
// value.in_set(v, value.list(...)).

import "core:encoding/json"

import "../../schema"
import "../../engine"

// ISO 639-1, sorted, captured 2026-08 (source: pycountry's bundled ISO
// 639-3 database, filtered to entries with an alpha-2 code). 184 codes.
ISO_639_1_LANGUAGE := []string {
	"aa", "ab", "ae", "af", "ak", "am", "an", "ar", "as", "av", "ay", "az",
	"ba", "be", "bg", "bi", "bm", "bn", "bo", "br", "bs", "ca", "ce", "ch",
	"co", "cr", "cs", "cu", "cv", "cy", "da", "de", "dv", "dz", "ee", "el",
	"en", "eo", "es", "et", "eu", "fa", "ff", "fi", "fj", "fo", "fr", "fy",
	"ga", "gd", "gl", "gn", "gu", "gv", "ha", "he", "hi", "ho", "hr", "ht",
	"hu", "hy", "hz", "ia", "id", "ie", "ig", "ii", "ik", "io", "is", "it",
	"iu", "ja", "jv", "ka", "kg", "ki", "kj", "kk", "kl", "km", "kn", "ko",
	"kr", "ks", "ku", "kv", "kw", "ky", "la", "lb", "lg", "li", "ln", "lo",
	"lt", "lu", "lv", "mg", "mh", "mi", "mk", "ml", "mn", "mr", "ms", "mt",
	"my", "na", "nb", "nd", "ne", "ng", "nl", "nn", "no", "nr", "nv", "ny",
	"oc", "oj", "om", "or", "os", "pa", "pi", "pl", "ps", "pt", "qu", "rm",
	"rn", "ro", "ru", "rw", "sa", "sc", "sd", "se", "sg", "sh", "si", "sk",
	"sl", "sm", "sn", "so", "sq", "sr", "ss", "st", "su", "sv", "sw", "ta",
	"te", "tg", "th", "ti", "tk", "tl", "tn", "to", "tr", "ts", "tt", "tw",
	"ty", "ug", "uk", "ur", "uz", "ve", "vi", "vo", "wa", "wo", "xh", "yi",
	"yo", "za", "zh", "zu",
}

schema_text_language_code := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "text.language_code",
	description = "Whether the text is a valid ISO 639-1 language code.",
	input       = {{name = "value", description = "The text to test.", shape = .Task, produces = {kind = .Text}}},
	output      = {kind = .Toggle},
	validate    = validate_text_language_code,
	compile     = compile_text_language_code,
}

validate_text_language_code :: proc(report: ^schema.Report, object: json.Object, path: string) -> schema.Produced {
	schema.validate_fields(report, object, path, schema_text_language_code)
	return {type = {kind = .Toggle}}
}

compile_text_language_code :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	value := schema.field(builder, object, "value")
	set := push_text_code_list(builder, ISO_639_1_LANGUAGE)
	return schema.push(builder, .In_Set, engine.node_operand(value), engine.node_operand(set))
}
