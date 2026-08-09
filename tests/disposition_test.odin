package tests

// The coverage disposition table: docs/validator-dispositions.md checks in
// exactly one disposition per Respect\Validation validator. This test
// parses that file at test time and enforces both halves of the claim the
// table makes.
//
// Completeness — the table's own first column IS the index claim, so it is
// pinned here as RESPECT_INDEX and checked both ways: every name in the
// index has exactly one row, and every row's name is in the index. A row
// silently dropped from the table, or a name silently added to it, fails
// this test; without the constant the table could shrink to one row and
// still "pass".
//
// Truthfulness — every disposition word is checked against the live
// catalog, not merely against the list of allowed words:
//
//   kernel primitive  the task id cell names a schema.find hit whose id is
//                     not .Invalid (it has its own engine Kind)
//   composite         a schema.find hit whose id IS .Invalid (it compiles
//                     away; no run-time existence)
//   alias             a schema.find_alias hit
//   host-backed       a schema.find hit (validate.service and the two
//                     predicate tasks are all shipped and impure)
//   composite (recipe documented; not shipped as a named task)
//                     deliberately NOT resolved: "not shipped as a named
//                     task" is precisely the claim, so there is nothing to
//                     find
//   rejected          not resolved either, but the third column must carry
//                     a reason — a bare "rejected" is not a disposition
//
// DISPOSITION_TABLE_PATH is relative to the test binary's working
// directory, which is the repo root when run the documented way,
// `odin test tests` (README.md) — the same path the read-failure message
// below names. Running the test binary from any other directory will
// fail that read.

import "core:os"
import "core:strings"
import "core:testing"

import "../schema"
import "../tasks"

// Importing tasks registers the catalogs; nothing here calls it directly.
_ :: tasks

DISPOSITION_TABLE_PATH :: "docs/validator-dispositions.md"

// How a disposition word is proved true against the live catalog.
Resolution :: enum {
	None, // rejected / recipe rows: nothing to resolve
	Kernel_Primitive, // schema.find, id != .Invalid
	Composite, // schema.find, id == .Invalid
	Alias, // schema.find_alias
	Registered, // schema.find, either id — host-backed
}

Allowed_Disposition :: struct {
	prefix:     string,
	resolution: Resolution,
}

// Order matters: the recipe phrasing starts with "composite", so it must
// be tried before the bare "composite" prefix.
ALLOWED_DISPOSITIONS := []Allowed_Disposition {
	{prefix = "composite (recipe documented; not shipped as a named task)", resolution = .None},
	{prefix = "kernel primitive", resolution = .Kernel_Primitive},
	{prefix = "alias", resolution = .Alias},
	{prefix = "composite", resolution = .Composite},
	{prefix = "host-backed", resolution = .Registered},
	{prefix = "rejected", resolution = .None},
}

// The Respect\Validation validators index, one entry per validator, as the
// table claims to cover it. Filesystem-facing names that Respect groups
// are listed individually here for the same reason the table lists them
// individually: one disposition per validator, not per group.
RESPECT_INDEX := []string {
	"allOf",
	"alnum",
	"alpha",
	"alwaysInvalid",
	"alwaysValid",
	"anyOf",
	"arrayType",
	"arrayVal",
	"attribute",
	"base",
	"base64",
	"between",
	"bic",
	"boolType",
	"boolVal",
	"bsn",
	"callableType",
	"callback",
	"charset",
	"cnh",
	"cnpj",
	"consonant",
	"contains",
	"containsAny",
	"control",
	"countryCode",
	"cpf",
	"creditCard",
	"currencyCode",
	"date",
	"dateTime",
	"decimal",
	"digit",
	"directory",
	"exists (file)",
	"executable",
	"extension",
	"file",
	"image",
	"mimetype",
	"readable",
	"size (file)",
	"symbolicLink",
	"uploaded",
	"writable",
	"domain",
	"each",
	"email",
	"endsWith",
	"equals",
	"equivalent",
	"even",
	"factor",
	"falseVal",
	"fibonacci",
	"filterVar",
	"finite",
	"floatType",
	"floatVal",
	"graph",
	"greaterThan",
	"hetu",
	"hexRgbColor",
	"iban",
	"identical",
	"imei",
	"in",
	"infinite",
	"instance",
	"intType",
	"intVal",
	"ip",
	"isbn",
	"iterableType",
	"json",
	"key",
	"keyExists",
	"keySet",
	"keyValue",
	"languageCode",
	"leapDate",
	"leapYear",
	"length",
	"lessThan",
	"lowercase",
	"luhn",
	"macAddress",
	"max",
	"maxAge",
	"minAge",
	"min",
	"multiple",
	"negative",
	"nfeAccessKey",
	"nif",
	"nip",
	"no",
	"noWhitespace",
	"noneOf",
	"not",
	"notBlank",
	"notEmoji",
	"notEmpty",
	"notOptional",
	"nullType",
	"number",
	"numericVal",
	"objectType",
	"odd",
	"oneOf",
	"optional",
	"perfectSquare",
	"pesel",
	"phone",
	"phpLabel",
	"pis",
	"polishIdCard",
	"portuguesePis",
	"positive",
	"postalCode",
	"primeNumber",
	"printable",
	"property",
	"punct",
	"regex",
	"resourceType",
	"roman",
	"scalarVal",
	"size",
	"slug",
	"sorted",
	"space",
	"startsWith",
	"stringType",
	"stringVal",
	"subdivisionCode",
	"subset",
	"time",
	"tld",
	"trueVal",
	"type",
	"unique",
	"uppercase",
	"url",
	"uuid",
	"version",
	"videoUrl",
	"vowel",
	"when",
	"yes",
}

@(test)
test_disposition_table_integrity :: proc(t: ^testing.T) {
	data, read_error := os.read_entire_file(DISPOSITION_TABLE_PATH, context.temp_allocator)
	testing.expectf(t, read_error == nil, "must be able to read %s (relative to the test binary's working directory): %v", DISPOSITION_TABLE_PATH, read_error)
	if read_error != nil {
		return
	}
	content := string(data)

	row_count := 0
	seen_names := make(map[string]int, allocator = context.temp_allocator)

	line_iterator := content
	for raw_line in strings.split_lines_iterator(&line_iterator) {
		line := strings.trim_space(raw_line)
		if !strings.has_prefix(line, "|") {
			continue
		}
		if strings.has_prefix(line, "|---") || strings.has_prefix(line, "| ---") {
			continue // the header/body separator, not a data row
		}

		cells := split_table_row(line)
		if len(cells) == 3 && cells[0] == "Respect validator" {
			continue // the header row
		}

		testing.expectf(t, len(cells) == 3, "table row must have exactly 3 cells, got %d: %q", len(cells), line)
		if len(cells) != 3 {
			continue
		}
		row_count += 1

		validator_name := cells[0]
		disposition := cells[1]
		task_id_cell := cells[2]

		seen_names[validator_name] = seen_names[validator_name] + 1
		testing.expectf(
			t,
			seen_names[validator_name] == 1,
			"validator %q appears in more than one table row; every validator gets exactly one disposition",
			validator_name,
		)
		testing.expectf(t, in_respect_index(validator_name), "table row %q is not a name in RESPECT_INDEX; add it to the index or remove the row", validator_name)

		matched: Maybe(Allowed_Disposition)
		for allowed in ALLOWED_DISPOSITIONS {
			if strings.has_prefix(disposition, allowed.prefix) {
				matched = allowed
				break
			}
		}
		testing.expectf(t, matched != nil, "disposition cell must start with one of the allowed values, got %q (validator %q)", disposition, validator_name)
		allowed, is_allowed := matched.?
		if !is_allowed {
			continue
		}

		// A rejection without a recorded reason is not a disposition, it
		// is a shrug. The reason lives in the third column.
		if allowed.prefix == "rejected" {
			testing.expectf(t, len(task_id_cell) > 0, "rejected row %q must record its reason in the third column", validator_name)
		}

		if allowed.resolution == .None {
			continue
		}
		testing.expectf(
			t,
			cell_resolves_as(task_id_cell, allowed.resolution),
			"row %q says %q, but its task id cell %q names no task the live catalog resolves that way",
			validator_name,
			disposition,
			task_id_cell,
		)
	}

	// Completeness, the other way round: nothing in the index may be
	// missing a row.
	for name in RESPECT_INDEX {
		testing.expectf(t, seen_names[name] == 1, "RESPECT_INDEX name %q has %d table rows; it must have exactly one", name, seen_names[name])
	}

	testing.expect_value(t, row_count, len(RESPECT_INDEX))
	testing.expectf(t, row_count > 100, "disposition table must have more than 100 data rows, got %d", row_count)
}

@(private = "file")
in_respect_index :: proc(name: string) -> bool {
	for candidate in RESPECT_INDEX {
		if candidate == name {
			return true
		}
	}
	return false
}

// Splits a markdown table row on "|", dropping the empty leading/trailing
// cells produced by the row's outer pipes, and trims each cell.
@(private = "file")
split_table_row :: proc(line: string) -> []string {
	raw := strings.split(line, "|", context.temp_allocator)
	cells := make([dynamic]string, context.temp_allocator)
	for index in 0 ..< len(raw) {
		if index == 0 || index == len(raw) - 1 {
			if strings.trim_space(raw[index]) == "" {
				continue
			}
		}
		append(&cells, strings.trim_space(raw[index]))
	}
	return cells[:]
}

// True when the cell contains at least one "module.name" token (lowercase
// letters/digits/underscores on each side of a single dot) that resolves
// the way `wanted` demands. A cell may carry more prose than one bare task
// id (the reason columns often do) and may name tasks of more than one
// category (the "ip" row names a composite and an alias), so every
// candidate token is tried — one hit of the wanted kind is enough.
@(private = "file")
cell_resolves_as :: proc(cell: string, wanted: Resolution) -> bool {
	text := cell
	position := 0
	for position < len(text) {
		start, end, found := scan_dotted_token(text, position)
		if !found {
			break
		}
		token := text[start:end]
		switch wanted {
		case .None:
			return true
		case .Kernel_Primitive:
			if found_schema, known := schema.find(token); known && found_schema.id != .Invalid {
				return true
			}
		case .Composite:
			if found_schema, known := schema.find(token); known && found_schema.id == .Invalid {
				return true
			}
		case .Alias:
			if _, known := schema.find_alias(token); known {
				return true
			}
		case .Registered:
			if _, known := schema.find(token); known {
				return true
			}
		}
		position = end
	}
	return false
}

@(private = "file")
is_token_rune :: proc(c: u8) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'
}

// Finds the next "word.word" token starting at or after from. word is a
// run of is_token_rune characters; the dot must be a single '.' with a
// token-rune run on each side, and the whole token must sit on a word
// boundary (not preceded or followed by another token rune) so partial
// matches like the "e" in "i.e." never register as a hit.
@(private = "file")
scan_dotted_token :: proc(text: string, from: int) -> (start: int, end: int, found: bool) {
	cursor := from
	for cursor < len(text) {
		if !is_token_rune(text[cursor]) {
			cursor += 1
			continue
		}
		word_start := cursor
		for cursor < len(text) && is_token_rune(text[cursor]) {
			cursor += 1
		}
		if cursor < len(text) && text[cursor] == '.' && cursor + 1 < len(text) && is_token_rune(text[cursor + 1]) {
			second_cursor := cursor + 1
			for second_cursor < len(text) && is_token_rune(text[second_cursor]) {
				second_cursor += 1
			}
			return word_start, second_cursor, true
		}
		// Not followed by a dotted second segment: keep scanning past this word.
	}
	return 0, 0, false
}
