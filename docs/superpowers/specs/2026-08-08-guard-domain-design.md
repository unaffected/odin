# The `guard` domain — robust validation for the Ruthless engine

Date: 2026-08-08. Status: approved (Cody), implemented in this change.

## Goal

Validation support comparable to Laravel / Respect Validation, expressed the
engine's way: every rule is a **component**. Predicates output booleans and
compose through the `logic` domain (`all` = allOf, `some` = anyOf, `none` =
noneOf); enforcement is one dedicated flow component that turns a false
condition into a run-time error with a message. This mirrors Respect's
`validate()` (boolean) versus `assert()` (failure with a message) split.

The former `comparison` domain is renamed to `guard` — shorter, and it names
what the components are: boolean conditions that gate progress.

## Naming rules (permanent)

- Lifecycle procs carry the domain: `<stage>_<domain>_<component>` —
  `resolve_guard_equals`, `compile_arithmetic_sum`, `validate_flow_guard`.
  Specification variables follow: `specification_guard_equals`. This is a
  sweep across every existing domain, making names collision-proof and
  grep-exact forever.
- Comparatives drop "than": `greater`, `greater_or_equal`, `less`,
  `less_or_equal`, `between`, `between_or_equal`.
- No symbols or wildcards in names; spelled-out words only. `is_any` is the
  spelled-out name for the total type guard.

## The guard catalog (all output a boolean)

| Group | Components | Fields |
|---|---|---|
| equality | `equals` | `left`, `right` — any components; deep value equality |
| ordering | `greater`, `greater_or_equal`, `less`, `less_or_equal` | `left`, `right` — number components |
| range | `between` (strict), `between_or_equal` (inclusive) | `value`, `minimum`, `maximum` — number components |
| type | `is_null`, `is_boolean`, `is_number`, `is_string`, `is_array`, `is_object`, `is_any` | `value` — any component; `is_any` always passes |
| number | `positive` (> 0), `negative` (< 0), `integer`, `divisible` | `value` (+ `divisor` for divisible; divisor 0 is Division_By_Zero) |
| string | `contains`, `starts_with`, `ends_with` | `value` + `search` / `prefix` / `suffix` — string components |
| pattern | `matches` | `value` — string component; `pattern` — literal regex string |

Deliberately absent: `length_between`, `minimum_length`, and friends. Instead
`collection/length` (string → rune count, array → element count, object →
entry count; anything else is a run-time Type_Mismatch) produces a number,
and the number guards do the rest — `between` over `length`. One measuring
component replaces a family of rules; that composition principle is what
keeps the coming ~200 components small. Format rules (`email`, `url`,
`uuid`, ...) are backlog items that follow the string-guard pattern.

## The failing `guard` component (flow domain)

```json
{"type": "guard",
 "condition": {"type": "greater", "left": ..., "right": ...},
 "message": "damage must exceed zero"}
```

- `condition`: boolean component. `message`: literal string (interned).
- Passes → outputs null (a natural `sequence` step). Fails → the new
  `Run_Error.Guard_Failed`, and the machine records the message in
  `Machine.failed_guard_message` so hosts and the CLI can say which guard
  fired. `machine.run` clears the field at the start of every run.

## Safety, per the three layers

- **Author time.** Typed guards state operand types in their specifications;
  the shared validator reports mismatches as always. `matches` compiles its
  pattern during validation, so a bad regex is an authoring problem with a
  path, not a run-time surprise (`report_invalid_pattern` in messages.odin).
- **Load time.** New kinds are appended to `Kind`, existing byte values keep
  their positions — format stays version 2 and old binaries load. `guard`
  typechecks its message string index; `matches` re-compiles its pattern
  (untrusted bytes) and refuses the program with the new
  `Load_Error.Invalid_Pattern` if it does not compile.
- **Run time.** Operand mismatches are `.Type_Mismatch`; `matches` compiles
  per resolution for now (precompiling at load is a noted optimization);
  `divisible` treats a zero divisor as `.Division_By_Zero`.

## Testing

Every new component gets pipeline round-trip coverage in
`compiler/compiler_test.odin`; the failing guard is tested end to end
(message surfaced through `machine.run`); author-time rejections (bad
regex, wrong operand types) and load-time rejections (bad message index,
bad pattern in the binary) are covered alongside the existing suites.
