package tests

// The coverage disposition table (Task 16): docs/validator-dispositions.md
// checks in exactly one disposition — kernel primitive | alias | composite
// | host-backed | rejected — per Respect\Validation validator. This test
// parses that file at test time and enforces its own integrity: every
// table row has exactly three cells, the disposition cell is one of the
// five allowed values, every kernel-primitive/alias/composite row's task
// id column names a token that actually resolves against the live
// catalog, and the table has more than 100 rows.
//
// host-backed rows are deliberately NOT resolved here: as of this table's
// landing (Task 16), the validate.exists family they name is Task 17's
// scope and does not exist in the catalog yet. Task 17's own landing is
// what proves those task ids real; this test only proves the disposition
// cell is one of the five allowed values for those rows.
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

Allowed_Disposition :: struct {
	prefix:      string,
	resolvable:  bool, // false for host-backed: its task id is Task 17 scope, not resolved here
}

ALLOWED_DISPOSITIONS := []Allowed_Disposition {
	{prefix = "kernel primitive", resolvable = true},
	{prefix = "alias", resolvable = true},
	{prefix = "composite", resolvable = true},
	{prefix = "host-backed", resolvable = false},
	{prefix = "rejected", resolvable = false},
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
	unresolved: [dynamic]string
	defer delete(unresolved)
	duplicated: [dynamic]string
	defer delete(duplicated)
	seen_names := make(map[string]bool, allocator = context.temp_allocator)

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
		if len(cells) == 3 && strings.trim_space(cells[0]) == "Respect validator" {
			continue // the header row
		}

		testing.expectf(t, len(cells) == 3, "table row must have exactly 3 cells, got %d: %q", len(cells), line)
		if len(cells) != 3 {
			continue
		}
		row_count += 1

		validator_name := strings.trim_space(cells[0])
		if seen_names[validator_name] {
			append(&duplicated, strings.clone(validator_name, context.temp_allocator))
		}
		seen_names[validator_name] = true

		disposition := strings.trim_space(cells[1])
		matched: Maybe(Allowed_Disposition)
		for allowed in ALLOWED_DISPOSITIONS {
			if strings.has_prefix(disposition, allowed.prefix) {
				matched = allowed
				break
			}
		}
		testing.expectf(t, matched != nil, "disposition cell must start with one of the five allowed values, got %q (validator %q)", disposition, strings.trim_space(cells[0]))
		allowed, is_allowed := matched.?
		if !is_allowed {
			continue
		}
		if !allowed.resolvable {
			continue // host-backed / rejected: no task id to resolve
		}

		task_id_cell := cells[2]
		if !cell_names_a_resolvable_task(task_id_cell) {
			append(&unresolved, strings.clone(strings.trim_space(cells[0]), context.temp_allocator))
		}
	}

	for name in unresolved {
		testing.expectf(t, false, "row %q (kernel primitive/alias/composite) names no task id that resolves via schema.find or schema.find_alias", name)
	}

	for name in duplicated {
		testing.expectf(t, false, "validator %q appears in more than one table row; every validator gets exactly one disposition", name)
	}

	testing.expectf(t, row_count > 100, "disposition table must have more than 100 data rows, got %d", row_count)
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
// as a registered task or alias. A cell may carry more prose than one
// bare task id (the reason columns often do), so every candidate token is
// tried — only one has to resolve.
@(private = "file")
cell_names_a_resolvable_task :: proc(cell: string) -> bool {
	text := cell
	position := 0
	for position < len(text) {
		start, end, found := scan_dotted_token(text, position)
		if !found {
			break
		}
		token := text[start:end]
		if _, known := schema.find(token); known {
			return true
		}
		if _, known := schema.find_alias(token); known {
			return true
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
