# Tasks, Verification, and Validation Platform — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rename components to tasks with dot-namespaced ids and module organization, add data-declared partial-application aliases, provenance, a `verify` task, a platform-wide finding bag with template rendering, the full validator catalog with a Respect\Validation disposition table, and service-backed validators — the complete round defined in `2026-08-08-tasks-verification-validation-platform.md`.

**Architecture:** The engine stays a narrow kernel: authored JSON → validate → emit → collapse → encode (`.rp` v5). All authoring ergonomics (aliases, provenance, derived specs, message rendering) live in the `schema`/`tasks`/`messages` layers and cost the serving binary zero bytes. New runtime Kinds are added only for irreducible checks; everything else is an alias (data) or composite (compile-time expansion).

**Tech Stack:** Odin. Test suite: `odin test tests`. CLI build: `odin build cli -out:bin/ruthless`.

## Global Constraints

- Wide authoring surface, narrow runtime kernel; authoring ergonomics cost the serving binary zero bytes and zero branches.
- No new runtime Kind unless a check is genuinely irreducible.
- An alias may bind and narrow, never modify.
- Naming: one exact name per concept, no abbreviations. Vocabulary: Schema/Task/Program/Engine/Host/Value; value types Text/Toggle/Number/List/Dictionary.
- Every compiler message is a complete sentence and lives in `schema/messages.odin` (or the new `messages` package for finding templates).
- All existing suites stay green after every task; `odin test tests` is the gate before every commit.
- Commit after every task with a conventional-commit message ending in the Claude Code trailer.

## Execution ground rules

- The full test suite must pass at every task boundary: `odin test tests`.
- Tests live in `tests/` (one package). New test files follow the existing naming: `tests/<area>_test.odin`, `package tests`, procs `@(test) test_name :: proc(t: ^testing.T)`.
- The compiler test helper pattern (see `tests/compiler_test.odin`) compiles JSON source strings with `compiler.compile` and asserts on the program or report.
- `context.temp_allocator` for transient data, explicit allocators for owned data — match existing files.

---

### Task 1: Rename "component" to "task" — wording, Shape enum, package name

**Files:**
- Rename directory: `components/` → `tasks/` (git mv; subdirectories unchanged for now)
- Modify: `components/catalog.odin` → `tasks/catalog.odin` (package name `tasks`)
- Modify: `schema/schema.odin` (Shape enum, doc comments)
- Modify: `schema/validate.odin`, `schema/messages.odin`, `schema/emit.odin`, `schema/report.odin`, `schema/collapse.odin`, `schema/builder.odin` (wording)
- Modify: `compiler/compiler.odin` (import path)
- Modify: `engine/*.odin` (doc comments only — "component" → "task")
- Modify: every `tasks/*/*.odin` (package unchanged, wording in comments)
- Modify: `README.md` (vocabulary table: Component → Task; layout section)
- Test: existing suite only — this task is behavior-neutral.

**Interfaces:**
- Consumes: current `schema.Shape.{Component, Component_List, Component_Map}`.
- Produces: `schema.Shape.{Task, Task_List, Task_Map}` — every later task uses these names. Package `tasks` at import path `"../tasks"`.

- [ ] **Step 1: Mechanical rename**

Exact renames, applied everywhere (declaration + all uses):

| Old | New |
|---|---|
| directory `components/` | `tasks/` |
| `package components` | `package tasks` |
| import `"../components"` | `"../tasks"` |
| `Shape.Component` | `Shape.Task` |
| `Shape.Component_List` | `Shape.Task_List` |
| `Shape.Component_Map` | `Shape.Task_Map` |
| `report_not_a_component` | `report_not_a_task` |
| `report_unknown_component` | `report_unknown_task` |

Message text changes in `schema/messages.odin` (complete sentences, task voice):
- "Expected a component object here." → "Expected a task object here."
- "Unknown component %q." → "Unknown task %q."
- every `component: string` parameter name → `task: string`; format strings unchanged otherwise.

Comment sweep: in `engine/`, `schema/`, `tasks/`, `compiler/`, `cli/` replace the word "component" with "task" in comments and doc headers (keep "task" lower-case mid-sentence). `schema.Schema` doc comment now reads "The whole of a task, in one record, in the task's own file".

- [ ] **Step 2: Build and run the suite**

Run: `odin test tests`
Expected: all 127 tests pass (pure rename).

- [ ] **Step 3: Update README vocabulary**

In `README.md`: vocabulary row "**Component** | One node in an authored document" becomes "**Task** | One node in an authored document (`number.sum`, `effect.log`, `flow.conditional`, ...)". Layout section: `components/` → `tasks/`.

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "refactor: rename component to task across packages, types, messages"
```

---

### Task 2: Module reorganization and dot-namespaced task ids

**Files:**
- Rename/move task files per the placement table below (git mv).
- Modify: every moved file's `schema.Schema.name` (dotted id) and package clause.
- Modify: `tasks/catalog.odin` (imports + list order by module)
- Modify: `engine/program.odin` (Kind renames only where the table says; bump `FORMAT_VERSION` to 5 in `engine/format.odin`)
- Modify: `examples/*.json` (dotted type names), regenerate `examples/*.rp`
- Modify: all `tests/*.odin` JSON fixtures
- Modify: `README.md` layout section
- Test: existing suite (updated fixtures) + `tests/format_test.odin` version expectation.

**Interfaces:**
- Produces: the canonical id table below. Every later task refers to tasks by these dotted ids. Proc names follow `<stage>_<module>_<name>` (e.g. `validate_number_sum`).

- [ ] **Step 1: Apply the placement table**

Placement rule: a task lives in the module of the type/domain of its primary operand. Fixed module set: `value`, `number`, `text`, `list`, `dictionary`, `guard`, `logic`, `flow`, `context`, `request`, `codec`, `effect`, `validate`.

| Old file | Old name | New file | New dotted id | Kind |
|---|---|---|---|---|
| value/noop.odin | noop | tasks/value/noop.odin | `value.noop` | .Noop |
| value/null.odin | null | tasks/value/null.odin | `value.null` | .Null |
| value/toggle.odin | toggle | tasks/value/toggle.odin | `value.toggle` | .Toggle |
| value/number.odin | number | tasks/value/number.odin | `value.number` | .Number |
| value/text.odin | text | tasks/value/text.odin | `value.text` | .Text |
| value/list.odin | list | tasks/value/list.odin | `value.list` | .List |
| value/dictionary.odin | dictionary | tasks/value/dictionary.odin | `value.dictionary` | .Dictionary |
| arithmetic/sum.odin | sum | tasks/number/sum.odin | `number.sum` | .Sum |
| arithmetic/product.odin | product | tasks/number/product.odin | `number.product` | .Product |
| arithmetic/quotient.odin | quotient | tasks/number/quotient.odin | `number.quotient` | .Quotient |
| arithmetic/remainder.odin | remainder | tasks/number/remainder.odin | `number.remainder` | .Remainder |
| guard/equals.odin | equals | tasks/guard/equal.odin | `guard.equal` | .Equal (renamed from .Equals) |
| guard/greater.odin | greater | tasks/guard/greater.odin | `guard.greater` | .Greater |
| guard/greater_or_equal.odin | greater_or_equal | tasks/guard/greater_or_equal.odin | `guard.greater_or_equal` | .Greater_Or_Equal |
| guard/less.odin | less | tasks/guard/less.odin | `guard.less` | .Less |
| guard/less_or_equal.odin | less_or_equal | tasks/guard/less_or_equal.odin | `guard.less_or_equal` | .Less_Or_Equal |
| guard/between.odin | between | tasks/guard/between.odin | `guard.between` | .Between |
| guard/between_or_equal.odin | between_or_equal | tasks/guard/between_or_equal.odin | `guard.between_or_equal` | .Between_Or_Equal |
| guard/positive.odin | positive | tasks/number/positive.odin | `number.positive` | .Positive |
| guard/negative.odin | negative | tasks/number/negative.odin | `number.negative` | .Negative |
| guard/integer.odin | integer | tasks/number/integer.odin | `number.integer` | .Integer |
| guard/divisible.odin | divisible | tasks/number/multiple_of.odin | `number.multiple_of` | .Multiple_Of (renamed from .Divisible) |
| guard/contains.odin | contains | tasks/text/contains.odin | `text.contains` | .Contains |
| guard/starts_with.odin | starts_with | tasks/text/starts_with.odin | `text.starts_with` | .Starts_With |
| guard/ends_with.odin | ends_with | tasks/text/ends_with.odin | `text.ends_with` | .Ends_With |
| guard/matches.odin | matches | tasks/text/matches.odin | `text.matches` | .Matches |
| guard/is_null.odin … is_any.odin | is_* | (removed in Task 3 — keep in place this task, names dotted `value.is_null` … `value.is_any`) | — | .Is_* |
| collection/length.odin | length | tasks/value/length.odin | `value.length` | .Length |
| collection/get.odin | get | tasks/value/get.odin | `value.get` | .Get |
| collection/reduce.odin | reduce | tasks/list/reduce.odin | `list.reduce` | .Reduce |
| logic/all.odin | all | tasks/logic/all.odin | `logic.all` | .All |
| logic/some.odin | some | tasks/logic/some.odin | `logic.some` | .Some |
| logic/none.odin | none | tasks/logic/none.odin | `logic.none` | .None_Of (renamed from .None to avoid clash with nothing — keep `.None` if it already compiles; do not rename if unnecessary) |
| effect/log.odin | log | tasks/effect/log.odin | `effect.log` | .Log |
| effect/random.odin | random | tasks/effect/random.odin | `effect.random` | .Random |
| flow/sequence.odin | sequence | tasks/flow/sequence.odin | `flow.sequence` | .Sequence |
| flow/conditional.odin | conditional | tasks/flow/conditional.odin | `flow.conditional` | .Conditional |
| flow/guard.odin | guard | tasks/flow/guard.odin | `flow.guard` | .Guard |
| context/get.odin | context_get | tasks/context/get.odin | `context.get` | .Context_Get |
| context/set.odin | context_set | tasks/context/set.odin | `context.set` | .Context_Set |
| context/exists.odin | context_exists | tasks/context/exists.odin | `context.exists` | .Context_Exists |
| context/type.odin | context_type | tasks/context/type.odin | `context.type` | .Context_Type |
| text/replace.odin | replace | tasks/text/replace.odin | `text.replace` | .Replace |
| codec/json_parse.odin | json_parse | tasks/codec/json_parse.odin | `codec.json_parse` | .Json_Parse |
| codec/json_print.odin | json_print | tasks/codec/json_print.odin | `codec.json_print` | .Json_Print |
| http/request_send.odin | request_send | tasks/request/send.odin | `request.send` | .Request_Send |
| http/request_create.odin | request_create | tasks/request/create.odin | `request.create` | (composite) |
| http/request_get.odin … request_delete.odin | request_get … | tasks/request/get.odin … | `request.get` … `request.delete` | (composites) |
| http/header_get.odin | header_get | tasks/request/header_get.odin | `request.header_get` | .Header_Get |
| http/header_set.odin | header_set | tasks/request/header_set.odin | `request.header_set` | .Header_Set |

Package clauses change to the new directory name (`package number`, `package request`, `package list`, …). The `context` directory keeps its `run_context` import alias in `tasks/catalog.odin`. Proc names re-derive from module + short name: `validate_number_sum`, `compile_request_send`, `resolve_value_length`, … (the `<stage>_<module>_<name>` collision-proof convention).

Note on `.None`: the Kind `.None` already exists and compiles; leave Kind names alone except `.Equals→.Equal` and `.Divisible→.Multiple_Of`.

- [ ] **Step 2: Bump the format version**

In `engine/format.odin`: `FORMAT_VERSION: u16 : 5` (Kind values shift this round; v4 binaries must not load). Update the format doc comment ("version 5") and the `tests/format_test.odin` expectations.

- [ ] **Step 3: Update fixtures and examples**

Every JSON `"type"` in `tests/*.odin` and `examples/*.json` becomes its dotted id (`"sum"` → `"number.sum"`, `"log"` → `"effect.log"`, `"context_get"` → `"context.get"`, `"request_get"` → `"request.get"`, …). Rebuild the CLI and regenerate every `examples/*.rp`:

```bash
odin build cli -out:bin/ruthless
for f in examples/*.json; do bin/ruthless compile "$f" -o "${f%.json}.rp"; done
```

- [ ] **Step 4: Run the suite**

Run: `odin test tests`
Expected: all tests pass.

- [ ] **Step 5: Update README layout + catalog listing**

README layout block lists the module set with one line per module and its tasks (the organized product surface the feature plan's "Done when" asks for).

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: dot-namespaced task ids organized by module; format v5"
```

---

### Task 3: `value.is_type` — consolidate the seven type guards into one kernel primitive

**Files:**
- Create: `tasks/value/is_type.odin`
- Delete: `tasks/value/is_null.odin`, `is_toggle.odin`, `is_number.odin`, `is_text.odin`, `is_list.odin`, `is_dictionary.odin`, `is_any.odin` (old guard/is_*.odin moved in Task 2)
- Modify: `engine/program.odin` (remove Kinds `.Is_Null … .Is_Any`, add `.Is_Type`)
- Modify: `tasks/catalog.odin` (registration list)
- Modify: `tests/guard_test.odin`, any fixture using `is_*`
- Test: `tests/guard_test.odin`

**Interfaces:**
- Produces: task `value.is_type(value: any task, type: choice)` → Toggle, Kind `.Is_Type`, pure. Choices: `"null"`, `"toggle"`, `"number"`, `"text"`, `"list"`, `"dictionary"`, `"any"`. Operand layout: `[0]` value node ref, `[1]` immediate holding the choice index (order above, 0-based). `"any"` answers true for every value. Task 5 declares `number.is_number` etc. as aliases of this task.

- [ ] **Step 1: Write the failing test**

In `tests/guard_test.odin` (replacing the old per-kind is_* tests):

```odin
@(test)
test_value_is_type :: proc(t: ^testing.T) {
	source := `{"type": "value.is_type", "value": {"type": "value.number", "value": 7}, "check": "number"}`
	// NOTE: the field is named "type" in JSON for the check parameter? No —
	// "type" is the task discriminator. The parameter field is named "kind".
	_ = source
}
```

The parameter cannot be named `type` (that field is the task discriminator). Name it `kind`:

```odin
@(test)
test_value_is_type :: proc(t: ^testing.T) {
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "flow.sequence", "steps": [
			{"type": "value.is_type", "value": {"type": "value.number", "value": 7}, "kind": "number"},
			{"type": "value.is_type", "value": {"type": "value.text", "value": "x"}, "kind": "number"},
			{"type": "value.is_type", "value": {"type": "value.null"}, "kind": "any"}
		]
	}`))
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	// collapse folds the pure sequence; run and inspect the last value
	result, error := engine.run(&program, engine.default_host())
	testing.expect_value(t, error, engine.Run_Error.None)
	testing.expect_value(t, result.(bool), true)
}
```

Also keep one negative-typing test: `value.is_type` with `kind: "float"` reports a choice problem naming `"kind"`.

- [ ] **Step 2: Run it, expect failure** (`unknown task "value.is_type"`).

- [ ] **Step 3: Implement**

`tasks/value/is_type.odin` — follow the structure of the removed `is_number` file exactly (Schema + five procs), with:

```odin
TYPE_CHOICES := []string{"null", "toggle", "number", "text", "list", "dictionary", "any"}

schema_value_is_type := schema.Schema {
	id          = .Is_Type,
	name        = "value.is_type",
	description = "Whether the value's run-time type is the named kind.",
	input       = {
		{name = "value", description = "The value to test.", shape = .Task, produces = {kind = .Any}},
		{name = "kind", description = "The type name to test for.", shape = .Choice, choices = TYPE_CHOICES},
	},
	output      = {kind = .Toggle},
	pure        = true,
	...
}
```

compile: `push(builder, .Is_Type, node_operand(value), immediate_operand(choice_index))` where choice_index is the position of the authored string in `TYPE_CHOICES`. typecheck: 2 operands, node ref + immediate < 7; types[index] = Toggle. resolve: `type_name_of(value)` compared to the choice name; `"any"` → true. verify: `verify_output(result, .Toggle)`.

Remove the seven `.Is_*` Kinds from `engine/program.odin`, add `.Is_Type`, remove the seven schemas from the catalog list, add `value.is_type`. Update every fixture that used `is_number`/`is_text`/… to `value.is_type` + `"kind"` (Task 5 restores the ergonomic names as aliases).

- [ ] **Step 4: Run the suite** — all green.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: value.is_type kernel primitive replaces the seven type guards"
```

---

### Task 4: Partial-application alias machinery

**Files:**
- Create: `schema/alias.odin`
- Modify: `schema/schema.odin` (`find` stays task-only; new `find_alias`)
- Modify: `schema/validate.odin` (alias-aware dispatch)
- Modify: `schema/emit.odin` (alias-aware dispatch)
- Modify: `schema/messages.odin` (unknown-task message covers aliases; new registration-assert helpers are plain asserts, not messages)
- Modify: `tasks/catalog.odin` (register alias lists; `verify_aliases` call)
- Test: `tests/alias_test.odin`

**Interfaces:**
- Consumes: `schema.Schema`, `schema.find`, `validate`, `emit`.
- Produces:

```odin
// schema/alias.odin
Bound :: union { bool, f64, string }

Binding :: struct {
	field: string,
	value: Bound,
}

Alias :: struct {
	name:        string, // dotted id, e.g. "number.is_number"
	description: string,
	target:      string, // a task name or another alias name
	bindings:    []Binding,
	narrow:      []Narrowed_Field, // optional spec-level narrowing of unbound fields
}

Narrowed_Field :: struct {
	field:    string,
	produces: engine.Type,
}

// Resolved at registration: the concrete task at the end of the chain plus
// every binding along it (inner bindings first; rebinding is refused).
Resolved_Alias :: struct {
	alias:    Alias,
	concrete: Schema,
	bindings: []Binding,
	input:    []Field, // the derived (narrowed) input spec: concrete input minus bound fields, narrow applied
}

aliases: []Alias                       // set by the tasks package
resolved_aliases: map[string]Resolved_Alias // built by resolve_aliases

find_alias :: proc(name: string) -> (resolved: Resolved_Alias, known: bool)
resolve_aliases :: proc()              // called once from tasks registration, after schemas is set
```

Later tasks (5, 10–15) only append `Alias` literals to per-module lists — one declaration each.

- [ ] **Step 1: Write the failing tests** (`tests/alias_test.odin`)

```odin
package tests

import "core:testing"
import "../compiler"
import "../engine"

// An alias validates with its own (narrowed) surface: bound fields are
// unknown fields on the alias.
@(test)
test_alias_rejects_bound_field :: proc(t: ^testing.T) {
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number",
		"value": {"type": "value.number", "value": 1},
		"kind": "text"
	}`))
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok)
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, "number.is_number") && strings.contains(problem.message, "kind") {
			found = true
		}
	}
	testing.expect(t, found)
	_ = program
}

// Golden rule: an alias chain compiles byte-identical to the hand-written
// primitive equivalent.
@(test)
test_alias_encodes_byte_identical :: proc(t: ^testing.T) {
	aliased, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_a)
	defer engine.destroy(&aliased)
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer compiler.destroy_report(&report_b)
	defer engine.destroy(&direct)
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(aliased.bytes, direct.bytes))
}
```

(Imports: add `core:strings`, `core:slice`. The context.get child keeps the program impure so collapse does not fold the whole tree away.)

A three-hop chain test lands in Task 5 once the chain exists.

- [ ] **Step 2: Run, expect failure** (`unknown task "number.is_number"`).

- [ ] **Step 3: Implement `schema/alias.odin`**

```odin
package schema

// Partial-application aliases: a task declared as another task with inputs
// pre-bound. Declarations are data — no compile procs. The alias's spec
// (narrowed input, output) derives from the target plus bindings; expansion
// happens in validate/emit dispatch, so compilation erases aliases
// completely and the collapse pass folds the bound literals.
//
// Hard rule: an alias binds and narrows, never modifies. Rebinding a field
// bound earlier in the chain is refused at registration.

import "core:encoding/json"

// ... (types exactly as in Interfaces above)

resolve_aliases :: proc() {
	resolved_aliases = make(map[string]Resolved_Alias)
	for alias in aliases {
		chain_bindings := make([dynamic]Binding)
		append(&chain_bindings, ..alias.bindings)
		target_name := alias.target
		concrete: Schema
		for {
			if task, is_task := find(target_name); is_task {
				concrete = task
				break
			}
			next_hop := false
			for candidate in aliases {
				if candidate.name == target_name {
					for binding in candidate.bindings {
						for earlier in chain_bindings {
							assert(earlier.field != binding.field, "an alias may not rebind a field its chain already binds")
						}
						append(&chain_bindings, binding)
					}
					target_name = candidate.target
					next_hop = true
					break
				}
			}
			assert(next_hop, "alias target is neither a task nor an alias")
		}
		// Every bound field must exist on the concrete task with a bindable shape.
		for binding in chain_bindings {
			position := -1
			for field, index in concrete.input {
				if field.name == binding.field { position = index }
			}
			assert(position >= 0, "alias binds a field the target does not declare")
		}
		// Derived input: concrete input minus bound fields, narrow applied.
		derived := make([dynamic]Field)
		outer: for field in concrete.input {
			for binding in chain_bindings {
				if binding.field == field.name { continue outer }
			}
			narrowed := field
			for narrow in alias.narrow {
				if narrow.field == field.name { narrowed.produces = narrow.produces }
			}
			append(&derived, narrowed)
		}
		resolved_aliases[alias.name] = {
			alias    = alias,
			concrete = concrete,
			bindings = chain_bindings[:],
			input    = derived[:],
		}
	}
}

find_alias :: proc(name: string) -> (resolved: Resolved_Alias, known: bool) {
	resolved, known = resolved_aliases[name]
	return
}

// The merged object the concrete task validates and compiles: the authored
// fields plus every bound field as a JSON literal, retyped to the concrete
// task. Built in the temp allocator.
merge_alias :: proc(resolved: Resolved_Alias, object: json.Object) -> json.Object {
	merged := make(json.Object, allocator = context.temp_allocator)
	for key, value in object {
		if key == "type" { continue }
		merged[key] = value
	}
	merged["type"] = json.String(resolved.concrete.name)
	for binding in resolved.bindings {
		field: Field
		for candidate in resolved.concrete.input {
			if candidate.name == binding.field { field = candidate }
		}
		merged[binding.field] = bound_json(field, binding.value)
	}
	return merged
}

// A bound literal in the shape the concrete field expects. Literal shapes
// bind directly; a Task-shaped field binds as the equivalent value.* task.
@(private = "file")
bound_json :: proc(field: Field, value: Bound) -> json.Value {
	switch literal in value {
	case bool:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.toggle")
			object["value"] = json.Boolean(literal)
			return object
		}
		return json.Boolean(literal)
	case f64:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.number")
			object["value"] = json.Float(literal)
			return object
		}
		return json.Float(literal)
	case string:
		if field.shape == .Task {
			object := make(json.Object, allocator = context.temp_allocator)
			object["type"] = json.String("value.text")
			object["value"] = json.String(literal)
			return object
		}
		return json.String(literal)
	}
	return nil
}

// Validation for an alias node: check the authored fields against the
// derived (narrowed) spec — so unknown-field and missing-field problems
// name the alias — then, on a clean surface, delegate the merged object to
// the concrete task's validate for the deep checks and the produced type.
validate_alias :: proc(report: ^Report, object: json.Object, path: string, resolved: Resolved_Alias) -> Produced {
	surface := Schema {
		name  = resolved.alias.name,
		input = resolved.input,
	}
	before := len(report.problems)
	// Surface pass: unknown fields (including attempts to author a bound
	// field) and missing required fields only — deep validation is the
	// concrete task's job, run once on the merged object.
	outer: for key in object {
		if key == "type" { continue }
		for field in surface.input {
			if key == field.name { continue outer }
		}
		report_unknown_field(report, path, surface.name, key)
	}
	for field in surface.input {
		if field.requirement == .Required {
			if _, present := object[field.name]; !present {
				report_missing_field(report, path, surface.name, field.name)
			}
		}
	}
	if len(report.problems) != before {
		return POISONED
	}
	merged := merge_alias(resolved, object)
	return resolved.concrete.validate(report, merged, path)
}
```

Dispatch changes:

`schema/validate.odin`, in `validate` after `find` fails:

```odin
	schema, known := find(component_name)
	if !known {
		if resolved, is_alias := find_alias(component_name); is_alias {
			return validate_alias(report, object, path, resolved), component_name
		}
		report_unknown_task(report, path, component_name)
		return POISONED, ""
	}
```

`schema/emit.odin`, in `emit`:

```odin
emit :: proc(builder: ^Builder, value: json.Value) -> u32 {
	object := value.(json.Object)
	name := string(object["type"].(json.String))
	if resolved, is_alias := find_alias(name); is_alias {
		merged := merge_alias(resolved, object)
		return resolved.concrete.compile(builder, merged)
	}
	schema, _ := find(name)
	return schema.compile(builder, object)
}
```

Known limitation (documented in `schema/alias.odin`'s header): deep problems found by the concrete task's validate (a field's child producing the wrong type, a bad regex in an author-supplied field) phrase their message with the concrete task's name. Paths are always exact. Run-time attribution (Task 6, provenance) always names the authored alias.

- [ ] **Step 4: Register from the tasks package**

`tasks/catalog.odin`, inside `register` after `schema.schemas = schema_catalog[:]`:

```odin
	schema.aliases = alias_catalog[:]
	schema.resolve_aliases()
```

with, for now, a starter list proving the machinery (grown in Task 5):

```odin
@(private)
alias_catalog := [?]schema.Alias {
	{name = "number.is_number", description = "Whether the value is a number.", target = "value.is_type", bindings = {{field = "kind", value = "number"}}},
}
```

Registration-time assertion notes: `resolve_aliases` asserts on unknown targets, rebinding, and unknown bound fields — an alias declaration mistake is a programmer error caught at startup of any binary that links the tasks package (tests do).

- [ ] **Step 5: Run the suite** — alias tests pass, everything green.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: partial-application aliases — data declarations, erased at compile"
```

---

### Task 5: The alias layer of the catalog — ergonomic names restored as declarations

**Files:**
- Create: `tasks/value/aliases.odin`, `tasks/number/aliases.odin`, `tasks/text/aliases.odin`, `tasks/list/aliases.odin`, `tasks/dictionary/aliases.odin`
- Modify: `tasks/catalog.odin` (aggregate the per-module lists)
- Create: `tasks/logic/not.odin` (composite — needed by `number.odd` and the validator catalog)
- Modify: `tests/alias_test.odin` (three-hop golden test)
- Test: `tests/alias_test.odin`, `tests/guard_test.odin`

**Interfaces:**
- Consumes: Task 4's `schema.Alias`.
- Produces: these authored names, used by every later fixture:
  - `value.is_null`, `value.is_toggle`, `number.is_number`, `text.is_text`, `list.is_list`, `dictionary.is_dictionary` — aliases of `value.is_type` binding `kind`.
  - `text.length`, `list.length`, `dictionary.length` — aliases of `value.length` narrowing `value` to Text/List/Dictionary respectively.
  - `list.get`, `dictionary.get` — aliases of `value.get` with narrow.
  - `number.even` — alias of `number.multiple_of` binding `divisor = 2` (check the actual field name on the moved multiple_of task; it is the second Task-shaped field).
  - `logic.not(condition)` — composite task compiling to `logic.none([condition])`; Kind `.Invalid`; output Toggle.
  - `number.odd` — composite in `tasks/number/odd.odin` compiling to `logic.not(number.even(value))` — i.e. its compile emits `.None` over the `.Multiple_Of` node. Declared as a composite Schema (id `.Invalid`) whose compile proc calls the multiple_of compile helpers directly.

- [ ] **Step 1: Write the three-hop golden test first**

Add a deliberate three-hop chain to prove erasure: in `tasks/number/aliases.odin` declare (permanently — it is also a real product name):

```odin
// number.is_integer_like — three hops for the golden erasure guarantee:
// number.whole = number.is_number narrowed; declared target chain:
//   number.whole -> number.is_number -> value.is_type
{name = "number.whole", description = "Whether the value is a number.", target = "number.is_number"},
```

Test in `tests/alias_test.odin`:

```odin
@(test)
test_three_hop_alias_chain_byte_identical :: proc(t: ^testing.T) {
	chained, report_a, ok_a := compiler.compile(transmute([]byte)string(`{
		"type": "number.whole", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	direct, report_b, ok_b := compiler.compile(transmute([]byte)string(`{
		"type": "value.is_type", "kind": "number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`))
	defer { compiler.destroy_report(&report_a); compiler.destroy_report(&report_b); engine.destroy(&chained); engine.destroy(&direct) }
	testing.expect(t, ok_a && ok_b)
	testing.expect(t, slice.equal(chained.bytes, direct.bytes))
}
```

- [ ] **Step 2: Run, expect failure** (unknown task `number.whole`).

- [ ] **Step 3: Declare the alias layer**

One `aliases_<module> := []schema.Alias{...}` list per file above, aggregated:

```odin
// tasks/catalog.odin
@(private)
alias_catalog_lists := [][]schema.Alias {
	value.aliases_value,
	number.aliases_number,
	text.aliases_text,
	list.aliases_list,
	dictionary.aliases_dictionary,
}
```

(flatten into one `[dynamic]schema.Alias` inside `register` before `resolve_aliases`). The `dictionary` and `list` directories may be new — create them with their aliases files (and `list/reduce.odin` moved in Task 2).

`tasks/logic/not.odin` — composite, modeled exactly on `tasks/request/get.odin`'s composite pattern:

```odin
schema_logic_not := schema.Schema {
	id          = .Invalid, // composite: compiles away
	name        = "logic.not",
	description = "Whether the condition is false.",
	input       = {{name = "condition", description = "The condition to negate.", shape = .Task, produces = {kind = .Toggle}}},
	output      = {kind = .Toggle},
	validate    = validate_logic_not,
	compile     = compile_logic_not,
}

compile_logic_not :: proc(builder: ^schema.Builder, object: json.Object) -> u32 {
	condition := schema.field(builder, object, "condition")
	return schema.push(builder, .None, engine.node_operand(condition))
}
```

(validate: `validate_fields` + return Toggle. Confirm `.None`'s operand contract in `tasks/logic/none.odin` — it takes node-ref operands directly, like all/some.)

- [ ] **Step 4: Restore ergonomic fixtures**

Anywhere Task 3 rewrote a fixture to raw `value.is_type`, prefer the alias name if that is what the original test read like (`number.is_number` etc.). Update `examples/*.json` similarly and regenerate `.rp` files.

- [ ] **Step 5: Run the suite** — green.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat: alias layer of the catalog — type guards, lengths, gets, parity"
```

---

### Task 6: Provenance — authored task id and path, author-side only

**Files:**
- Create: `schema/provenance.odin`
- Modify: `schema/builder.odin` (origin fields; stamping in `push`)
- Modify: `schema/emit.odin` (path threading; origin save/restore)
- Modify: `schema/collapse.odin` (provenance remap)
- Modify: `compiler/compiler.odin` (`compile` gains an optional provenance out-parameter)
- Modify: `engine/engine.odin` + `engine/resolve.odin` (`failed_node`)
- Modify: `cli/main.odin` (`--provenance` sidecar on compile; attribution on run)
- Test: `tests/provenance_test.odin`

**Interfaces:**
- Produces:

```odin
// schema/provenance.odin
package schema

// Where a compiled node came from: the task name the author actually wrote
// (an alias keeps its alias name) and the authored document path. A side
// artifact of the authoring build — never encoded into the serving binary.
Provenance :: struct {
	task: string,
	path: string,
}
```

```odin
// engine/engine.odin
NO_FAILED_NODE :: max(u32)
Engine :: struct {
	...
	// The node whose resolve or verify first failed the run (innermost),
	// NO_FAILED_NODE while none has. For hosts and the CLI to attribute
	// errors through authoring-side provenance.
	failed_node: u32,
}
```

`compiler.compile` signature becomes:

```odin
compile :: proc(source: []byte, allocator := context.allocator, provenance: ^[dynamic]Provenance = nil) -> (program: engine.Program, report: Report, ok: bool)
```

When `provenance` is non-nil it is filled with one entry per node of the returned (collapsed, loaded) program, index-aligned with `program.nodes`. Strings in it are allocated from `allocator` and owned by the caller.

- [ ] **Step 1: Write the failing tests**

`tests/provenance_test.odin`:

```odin
package tests

import "core:testing"
import "../compiler"
import "../engine"
import "../schema"

// A run error inside an alias expansion names the authored task and path.
@(test)
test_run_error_attributes_to_authored_alias :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance { delete(entry.task); delete(entry.path) }
		delete(provenance)
	}
	// number.is_number's value comes from context at run time; feeding text
	// is fine (is_type answers false) — so use quotient by a context zero to
	// force a run error inside an aliased subtree instead:
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "flow.guard",
		"condition": {"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "missing"}}},
		"message": "must be a number"
	}`), context.allocator, &provenance)
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	testing.expect_value(t, len(provenance), len(program.nodes))

	result, error := engine.run(&program, engine.default_host()) // no context seeded -> context.get fails
	_ = result
	testing.expect(t, error != .None)
	// run() resets failed_node; re-run through an explicit engine to read it:
	run_context := engine.make_context()
	defer engine.destroy_context(&run_context)
	running := engine.Engine{program = &program, host = engine.default_host(), run_context = &run_context}
	defer delete(running.frames)
	_, run_error := engine.run(&running)
	testing.expect(t, run_error != .None)
	testing.expect(t, running.failed_node != engine.NO_FAILED_NODE)
	blamed := provenance[running.failed_node]
	// The failing node is the context.get the author wrote:
	testing.expect_value(t, blamed.task, "context.get")
	testing.expect(t, strings.contains(blamed.path, "$.condition.value"))
}

// A node emitted by alias/composite expansion is stamped with the authored name.
@(test)
test_expansion_nodes_carry_authored_name :: proc(t: ^testing.T) {
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance { delete(entry.task); delete(entry.path) }
		delete(provenance)
	}
	program, report, ok := compiler.compile(transmute([]byte)string(`{
		"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "x"}}
	}`), context.allocator, &provenance)
	defer compiler.destroy_report(&report)
	defer engine.destroy(&program)
	testing.expect(t, ok)
	// The root .Is_Type node was authored as "number.is_number" at "$".
	root := provenance[program.root]
	testing.expect_value(t, root.task, "number.is_number")
	testing.expect_value(t, root.path, "$")
}

// Serving binaries carry zero provenance bytes: compiling with and without
// the side artifact yields identical bytes.
@(test)
test_serving_binary_free_of_provenance :: proc(t: ^testing.T) {
	source := transmute([]byte)string(`{"type": "number.sum", "values": [{"type": "value.number", "value": 1}, {"type": "context.get", "key": {"type": "value.text", "value": "x"}}]}`)
	provenance := make([dynamic]schema.Provenance)
	defer {
		for entry in provenance { delete(entry.task); delete(entry.path) }
		delete(provenance)
	}
	with, report_a, _ := compiler.compile(source, context.allocator, &provenance)
	without, report_b, _ := compiler.compile(source)
	defer { compiler.destroy_report(&report_a); compiler.destroy_report(&report_b); engine.destroy(&with); engine.destroy(&without) }
	testing.expect(t, slice.equal(with.bytes, without.bytes))
}
```

(Check `number.sum`'s field name — `values` per the existing sum file — and adjust the fixture if it differs.)

- [ ] **Step 2: Run, expect compile failures** (no `Provenance`, no third parameter, no `failed_node`).

- [ ] **Step 3: Implement authoring-side stamping**

`schema/builder.odin` — add to `Builder`:

```odin
	// Provenance stamping: when recording is on, push() stamps every node
	// with the task name the author wrote and its document path.
	provenance:  [dynamic]Provenance, // parallel to nodes; empty when recording is off
	origin_task: string,              // current authored task name (alias name pre-expansion)
	origin_path: string,              // current authored document path
	record:      bool,
```

`push` appends `{origin_task, origin_path}` to `builder.provenance` when `builder.record` (strings are temp-lived here; the compiler clones on handoff).

`schema/emit.odin` — thread paths and origins:

```odin
emit :: proc(builder: ^Builder, value: json.Value, path := "$") -> u32 {
	object := value.(json.Object)
	name := string(object["type"].(json.String))
	saved_task, saved_path := builder.origin_task, builder.origin_path
	builder.origin_task, builder.origin_path = name, path
	defer { builder.origin_task, builder.origin_path = saved_task, saved_path }
	if resolved, is_alias := find_alias(name); is_alias {
		merged := merge_alias(resolved, object)
		return resolved.concrete.compile(builder, merged)
	}
	schema, _ := find(name)
	return schema.compile(builder, object)
}
```

Field readers extend the current origin path (they run inside a task's compile, when `origin_path` is that task's own path):

```odin
field :: proc(builder: ^Builder, object: json.Object, field: string) -> u32 {
	return emit(builder, object[field], fmt.tprintf("%s.%s", builder.origin_path, field))
}
```

`optional_field` the same; `list_field` uses `fmt.tprintf("%s.%s[%d]", builder.origin_path, field, position)`; `map_field` uses `fmt.tprintf("%s.%s.%s", builder.origin_path, field, name)` — matching `validate`'s path grammar exactly. (Add `import "core:fmt"` to emit.odin.)

Note: a bound field's synthesized literal (`bound_json`) emits under the alias's own path with the alias's name — correct: the author wrote the alias.

`schema/collapse.odin` — remap provenance alongside nodes. Add at the top of pass four:

```odin
	rebuilt_provenance := make([dynamic]Provenance, builder.allocator)
	stamping := builder.record
```

- In the `picked … NO_TARGET` branch (a rebuilt `.Null`): append the conditional's own provenance entry.
- In the `foldable` branch: note `before := len(rebuilt_nodes)`, call `emit_literal`, then append the folded node's provenance entry once per node added (`len(rebuilt_nodes) - before` times).
- In the copy branch: append the node's own entry.
- After swapping pools: `delete(builder.provenance); builder.provenance = rebuilt_provenance` (when stamping; otherwise delete the empty rebuilt list).

`compiler/compiler.odin`:

```odin
compile :: proc(source: []byte, allocator := context.allocator, provenance: ^[dynamic]schema.Provenance = nil) -> (program: engine.Program, report: Report, ok: bool) {
	...
	builder := schema.make_builder(allocator)
	builder.record = provenance != nil
	if builder.record {
		builder.provenance = make([dynamic]schema.Provenance, allocator)
	}
	...
	// after load succeeds:
	if provenance != nil {
		for entry in builder.provenance {
			append(provenance, schema.Provenance{
				task = strings.clone(entry.task, allocator),
				path = strings.clone(entry.path, allocator),
			})
		}
	}
	return program, report, true
}
```

(`builder.provenance`'s own strings are temp/json-document-lived; cloning at handoff decouples the caller from the parsed document. Add `delete(builder.provenance)` to `destroy_builder`. Export `Provenance :: schema.Provenance` from the compiler package for callers.)

- [ ] **Step 4: Implement engine attribution**

`engine/engine.odin`: add the `failed_node` field and `NO_FAILED_NODE` constant; `run_engine` sets `engine.failed_node = NO_FAILED_NODE` next to the `failed_guard_message` reset.

`engine/resolve.odin`, in `resolve`, both failure paths:

```odin
	result, error = runtime_rules.resolve(engine, node)
	if error != .None {
		if engine.failed_node == NO_FAILED_NODE { engine.failed_node = index }
		return nil, error
	}
	verify_error := runtime_rules.verify(engine, node, result)
	if verify_error != .None {
		if engine.failed_node == NO_FAILED_NODE { engine.failed_node = index }
		return nil, verify_error
	}
	return result, .None
```

(The innermost failing node wins because children resolve before their parents and the sentinel is only overwritten once.)

- [ ] **Step 5: CLI sidecar**

`cli/main.odin`: `ruthless compile x.json -o x.rp --provenance x.prov` writes one line per node — `index<TAB>task<TAB>path`. `ruthless run x.rp --provenance x.prov` loads the sidecar (when given) and, on a run error, prints `error in <task> at <path> (<Run_Error>)` using `failed_node`. Follow the existing flag-parsing style in `cli/main.odin`.

- [ ] **Step 6: Run the suite** — green.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: provenance — authored task and path per node, engine failed-node attribution"
```

---

### Task 7: The finding — one result shape platform-wide

**Files:**
- Create: `engine/finding.odin`
- Modify: `engine/engine.odin` (findings bag on Engine; reset per run)
- Modify: `schema/report.odin` (Problem converges on the finding shape)
- Modify: `schema/messages.odin` (constructors carry rule + parameters)
- Test: `tests/finding_test.odin`

**Interfaces:**
- Produces:

```odin
// engine/finding.odin
package engine

// One structured validation finding: locale-free data. Producers: runtime
// record validation (validate.rule), verify mismatches, author-time schema
// validation (schema.Problem embeds one), migration impact errors. The
// rendering layer (messages package) turns findings into sentences.
Finding :: struct {
	path:       string,           // value path: "shipping.address", "items.2.quantity"
	rule:       string,           // rule id: "required", "min_length", "email"
	negated:    bool,             // produced under a not-wrapper; selects the negated template
	parameters: map[string]Value, // template parameters, e.g. {"min": 8}
}

// Appends a finding to the engine's bag, deep-cloning path and parameters
// into the bag's allocator so findings outlive the temp allocator.
append_finding :: proc(engine: ^Engine, path: string, rule: string, negated: bool, parameters: map[string]Value)

destroy_findings :: proc(engine: ^Engine)
```

Engine gains `findings: [dynamic]Finding` (allocated lazily on first append, `context.allocator` of the appending call — give Engine a `findings_allocator` defaulting in `run_engine` to `context.allocator`). `run_engine` resets the bag (destroying any prior contents) next to `failed_guard_message`.

`schema/report.odin`:

```odin
Problem :: struct {
	path:       string,
	rule:       string,            // rule id, machine-readable ("unknown_field", "missing_field", ...)
	parameters: map[string]string, // author-time parameters are all text
	message:    string,            // rendered sentence (unchanged behavior)
}
```

Every `report_*` constructor in `schema/messages.odin` now passes its rule id and parameters through `problem` (which clones them into the report allocator); the rendered `message` behavior is unchanged so no existing test breaks. Rule ids: `invalid_json`, `not_a_task`, `missing_type`, `type_not_text`, `unknown_task`, `unknown_field`, `missing_field`, `field_not_toggle`, `field_not_number`, `field_not_text`, `field_not_list`, `field_not_dictionary`, `field_not_choice`, `must_produce`, `element_must_produce`, `entry_must_produce`, `invalid_pattern`, `not_measurable`, `collapse_failure`, `reserved_key`. Parameters carry the interpolatable pieces (`task`, `field`, `expected`, `actual`, `given`, ...). `destroy_report` frees the new fields.

- [ ] **Step 1: Write the failing test**

```odin
// tests/finding_test.odin
package tests

import "core:testing"
import "../compiler"
import "../engine"

@(test)
test_report_problems_carry_rule_and_parameters :: proc(t: ^testing.T) {
	_, report, ok := compiler.compile(transmute([]byte)string(`{"type": "no.such_task"}`))
	defer compiler.destroy_report(&report)
	testing.expect(t, !ok)
	testing.expect_value(t, len(report.problems), 1)
	testing.expect_value(t, report.problems[0].rule, "unknown_task")
	testing.expect_value(t, report.problems[0].parameters["task"], "no.such_task")
}

@(test)
test_engine_finding_bag_clones_and_resets :: proc(t: ^testing.T) {
	running := engine.Engine{}
	engine.append_finding(&running, "items.2.quantity", "min", false, {"min" = engine.Value(f64(1))})
	testing.expect_value(t, len(running.findings), 1)
	testing.expect_value(t, running.findings[0].path, "items.2.quantity")
	testing.expect_value(t, running.findings[0].parameters["min"].(f64), 1)
	engine.destroy_findings(&running)
	testing.expect_value(t, len(running.findings), 0)
}
```

- [ ] **Step 2: Run, expect failure.**

- [ ] **Step 3: Implement** `engine/finding.odin` (clone with `clone_value` / `strings.clone`), the Engine fields + reset, and the messages/report rework. Keep every rendered sentence byte-identical to today's.

- [ ] **Step 4: Run the suite** — green (existing message assertions unchanged).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: structured findings — engine bag, report problems converge on the shape"
```

---

### Task 8: The messages package — templates, labels, locales, resolution order

**Files:**
- Create: `messages/messages.odin` (package `messages`)
- Create: `messages/catalog.odin` (the default rule templates — grown by Tasks 10–15)
- Test: `tests/messages_test.odin`

**Interfaces:**
- Consumes: `engine.Finding`, `engine.Value`.
- Produces:

```odin
package messages

// Findings are locale-free data; this package is the rendering layer.
// Resolution order for a finding's template:
//   field-level override -> application-level override -> locale catalog -> rule default.
// Every rule ships a default message and a negated-form message (for rules
// under a not-wrapper).

import "../engine"

Template :: struct {
	message: string, // "The {field} must be at least {min} characters."
	negated: string, // "The {field} must not be at least {min} characters."
}

Catalog :: struct {
	locale:    string,                  // "en", "pt-BR", ...
	templates: map[string]Template,     // rule id -> template
}

Options :: struct {
	locale:                string,
	labels:                map[string]string,   // path -> human label ("delivery address")
	field_overrides:       map[string]Template, // "path/rule" key (join with '/') -> template
	application_overrides: map[string]Template, // rule id -> template
	catalogs:              []Catalog,           // locale catalogs, searched by Options.locale
}

// The built-in default templates, registered per rule id by the validator
// catalog (messages/catalog.odin) — the last resort of the resolution order.
defaults: map[string]Template

// Renders one finding to a complete sentence in the given allocator.
// {field} interpolates the label for finding.path (falling back to the path
// itself); every other {name} interpolates parameters[name] (numbers render
// bare — 8, not 8.000 —, text renders bare, lists render comma-joined).
// A finding whose rule has no template anywhere renders:
//   "The {field} is invalid ({rule})."
render :: proc(finding: engine.Finding, options: Options, allocator := context.allocator) -> string

field_override_key :: proc(path: string, rule: string, allocator := context.allocator) -> string // "path/rule"
```

- [ ] **Step 1: Write the failing tests**

```odin
// tests/messages_test.odin
package tests

import "core:testing"
import "../engine"
import "../messages"

make_finding :: proc(path, rule: string, negated := false) -> engine.Finding {
	return {path = path, rule = rule, negated = negated,
		parameters = {"min" = engine.Value(f64(8))}}
}

@(test)
test_render_resolution_order :: proc(t: ^testing.T) {
	finding := make_finding("shipping.address_line_1", "min_length")
	options := messages.Options {
		labels = {"shipping.address_line_1" = "delivery address"},
		catalogs = {
			{locale = "en", templates = {"min_length" = {message = "Catalog says {field} needs {min}.", negated = "Catalog negated."}}},
		},
		locale = "en",
	}
	// 4th: rule default
	messages.defaults["min_length"] = {message = "The {field} must be at least {min} characters.", negated = "The {field} must be shorter than {min} characters."}
	// locale catalog beats default:
	rendered := messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "Catalog says delivery address needs 8.")
	// application override beats catalog:
	options.application_overrides = {"min_length" = {message = "App says {field}.", negated = ""}}
	rendered = messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "App says delivery address.")
	// field override beats everything:
	options.field_overrides = {"shipping.address_line_1/min_length" = {message = "Field override {min}.", negated = ""}}
	rendered = messages.render(finding, options, context.temp_allocator)
	testing.expect_value(t, rendered, "Field override 8.")
}

@(test)
test_render_negated_and_fallbacks :: proc(t: ^testing.T) {
	finding := make_finding("code", "min_length", true)
	messages.defaults["min_length"] = {message = "m", negated = "The {field} must be shorter than {min} characters."}
	rendered := messages.render(finding, messages.Options{}, context.temp_allocator)
	testing.expect_value(t, rendered, "The code must be shorter than 8 characters.")
	unknown := engine.Finding{path = "x", rule = "no_such_rule"}
	rendered = messages.render(unknown, messages.Options{}, context.temp_allocator)
	testing.expect_value(t, rendered, "The x is invalid (no_such_rule).")
}
```

- [ ] **Step 2: Run, expect failure.**

- [ ] **Step 3: Implement.** Interpolation: scan the template, on `{name}` look up `"field"` (label or path) or `parameters[name]`; format numbers with `%g`-style bare rendering (`fmt` `%v` on f64 prints `8.000` — write a `format_parameter` that uses `strconv` / checks for whole numbers and prints `%.0f` when whole, `%v` otherwise); unknown `{name}` renders as-is (literal `{name}`), never panics. Build with `strings.builder_make(allocator)`.

- [ ] **Step 4: Run the suite** — green.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: messages package — template rendering, labels, locale catalogs, overrides"
```

---

### Task 9: The `rule` bridge and the validate module — findings from predicates

**Files:**
- Create: `tasks/validate/rule.odin` (Kind `.Rule`)
- Create: `tasks/validate/field.odin` (composite — bail-per-field grouping)
- Create: `tasks/validate/record.odin` (composite — collect-all across fields)
- Modify: `engine/program.odin` (add `.Rule`)
- Modify: `tasks/catalog.odin`
- Test: `tests/validate_test.odin`

**Interfaces:**
- Produces:

`validate.rule` — Kind `.Rule`, impure (it appends to the engine's bag — never folded), output Toggle (did the predicate pass):

```
input:
  check      Task -> Toggle   the predicate
  path       Task -> Text     the value path the finding points at (dynamic so list.each can build "items.2.quantity")
  rule       Text_Literal     the rule id
  negated    Toggle_Literal, optional (default false) — the not-wrapper: the rule passes when check is FALSE, and its finding renders the negated template
  parameters Task -> Dictionary, optional — template parameters
```

Operand layout: `[0]` check node, `[1]` path node, `[2]` rule text ref, `[3]` negated immediate (0/1), `[4]` parameters node (optional; count 4 or 5).

resolve: evaluate path first (text), then parameters (dictionary, may be absent → nil), then check (toggle). `passed := check_value != negated` (negation inverts the expectation). When not passed: `append_finding(engine, path, rule, negated, parameters)`. Output `passed`.

`validate.field` — composite. Bail-per-field: the first failing rule suppresses the field's remaining checks — one finding per field per underlying cause.

```
input:
  checks  Task_List -> Toggle   the rules for one field, document order
output: Toggle (all checks passed)
```

Its compile emits a right-nested conditional chain (short-circuit AND that stops resolving — and therefore stops appending findings — at the first failure):

```
compile(checks = [c1, c2, c3]) =>
  flow.conditional(condition: c1, on_pass: flow.conditional(condition: c2, on_pass: c3, on_fail: value.toggle(false)), on_fail: value.toggle(false))
```

Concretely, `compile_validate_field` walks the emitted check nodes right-to-left pushing `.Conditional` nodes with `.Toggle`-literal false arms (`push(builder, .Toggle, immediate_operand(0))`). A single check compiles to just that check. Empty lists are refused at validate time (`report_missing_field`-style problem: reuse choice/shape machinery — a `checks` list must have at least one element; add message `report_empty_checks` with rule id `empty_checks`: "The \"checks\" field of %q must have at least one rule.").

(Check the exact operand order `flow.conditional` expects in `tasks/flow/conditional.odin` — condition, on_pass, on_fail — and match it.)

`validate.record` — composite. Collect-all across fields, deterministic document order, output Toggle (record valid):

```
input:
  fields  Task_List -> Toggle   one validate.field (or any toggle task) per field
compile([f1, f2, ...]) => logic.all over the field nodes? NO — logic.all
  short-circuits nothing today but must not bail across fields even if it
  did. Emit .All only if tasks/logic/all.odin resolves every child
  unconditionally; otherwise emit a flow.sequence of the field checks
  followed by... sequence outputs the last value.
```

Decision (verify in `tasks/logic/all.odin` at implementation time): if `resolve_logic_all` resolves all children before answering (no early break), compile `validate.record` to `.All` directly. If it breaks early, emit instead: `.Sequence` whose steps are the field nodes, then it needs the conjunction — in that case add operand shape: compile each field node, then push `.All` over them anyway BUT first patch `resolve_logic_all` to resolve every child before combining (a behavior-preserving change for pure programs, and the correct collect-all semantics for finding producers). Prefer the patch: logic.all/some/none resolve all children, no early exit — document in their file headers that finding-producing children rely on it.

- [ ] **Step 1: Write the failing tests**

```odin
// tests/validate_test.odin
package tests

import "core:testing"
import "core:strings"
import "../compiler"
import "../engine"

run_with_context :: proc(t: ^testing.T, source: string, seed: map[string]engine.Value) -> (running: engine.Engine, program: ^engine.Program, result: engine.Value, error: engine.Run_Error) {
	// helper: compile, seed a context, run through an explicit engine so the
	// findings bag survives; caller destroys. (Full body in the test file —
	// mirror run_with_context-style helpers already in tests/context_test.odin.)
}

@(test)
test_rule_appends_finding_on_failure :: proc(t: ^testing.T) {
	source := `{
		"type": "validate.rule",
		"check": {"type": "guard.greater", "left": {"type": "context.get", "key": {"type": "value.text", "value": "age"}}, "right": {"type": "value.number", "value": 17}},
		"path": {"type": "value.text", "value": "age"},
		"rule": "min",
		"parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 18}}}
	}`
	// seed age = 10 -> finding {path: "age", rule: "min", parameters.min: 18}, output false
	// seed age = 30 -> no finding, output true
}

@(test)
test_field_bails_after_first_failure :: proc(t: ^testing.T) {
	// validate.field with checks = [required-style rule that fails, min_length rule]
	// -> exactly ONE finding (the first), and the second rule never runs.
}

@(test)
test_record_collects_across_fields_in_document_order :: proc(t: ^testing.T) {
	// validate.record over two validate.fields that both fail ->
	// two findings, ordered [field1's, field2's]; output false.
}
```

(Write the three bodies out fully in the test file using the helper; assert on `running.findings` contents and order. Check `guard.greater`'s field names — `left`/`right` per the existing greater file — and correct if they differ.)

- [ ] **Step 2: Run, expect failure.**

- [ ] **Step 3: Implement** `.Rule` (schema+procs modeled on `flow/guard.odin`, resolve as specified, `pure = false`), the two composites, catalog registration, and — if needed — the logic.all/some/none no-early-exit patch with doc comments.

- [ ] **Step 4: Run the suite** — green.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: validate.rule bridge, validate.field bail-per-field, validate.record collect-all"
```

---

### Task 10: `verify` — opt-in verification of untrusted outputs

**Files:**
- Create: `tasks/value/verify.odin` (Kind `.Verify`)
- Create: `engine/spec.odin` (the flattened schema spec walked at run time)
- Modify: `engine/program.odin` (add `.Verify`), `engine/resolve.odin` (add `.Verification_Failed` to Run_Error)
- Modify: `tasks/catalog.odin`
- Test: `tests/verify_test.odin`

**Interfaces:**
- Produces: task `value.verify(value, schema)` → the value itself on match; `.Verification_Failed` plus findings on mismatch. `pure = false` (it emits findings; and its value operand is virtually always impure anyway).

Authored shape:

```json
{"type": "value.verify",
 "value": {"type": "request.get", "url": {"type": "value.text", "value": "..."}},
 "schema": {"type": "value.dictionary", "entries": {
    "type": {"type": "value.text", "value": "object"},
    "properties": {"type": "value.dictionary", "entries": {
       "name": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "string"}}},
       "age":  {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}}},
    "required": {"type": "value.list", "values": [{"type": "value.text", "value": "name"}]}}}}
```

The schema is an ordinary dictionary value in the MCP style: `type` ∈ {"null","boolean","number","string","array","object"}, `properties` (object), `required` (array of strings), `items` (schema). Supported subset fixed for this round: type / properties / required / items. Unknown schema keys are ignored (forward compatibility), non-schema-shaped dictionaries fail authoring for the static path and produce a `schema_invalid` finding for the dynamic path.

**The flattened spec** (`engine/spec.odin`): a static schema compiles to operand words — no dictionary walk, no interpretation at run time. Preorder encoding, three-plus words per spec node:

```
word 0: immediate — expected kind (low 3 bits: 0 null, 1 toggle, 2 number, 3 text, 4 list, 5 dictionary)
                    | flag 0x8 (required — for property entries)
                    | property count << 4 (dictionaries)
word 1: text ref — property name ("" interned for the root and for items)
word 2 (lists only): recurse: the item spec follows immediately (preorder)
dictionaries: each property's spec follows in sorted name order (preorder)
```

`engine/spec.odin` exposes:

```odin
// Walks `value` against the flattened spec starting at words[cursor],
// appending findings (rules: "type" with parameters {expected, actual};
// "required" for a missing property) under `path`. Returns the cursor past
// this spec node and whether the value matched.
check_flat_spec :: proc(engine: ^Engine, words: []u32, cursor: int, value: Value, path: string) -> (next: int, matched: bool)

// The dynamic counterpart: interprets a schema Dictionary value at run
// time. Both paths produce identical findings for identical mismatches.
check_dynamic_schema :: proc(engine: ^Engine, schema_value: Value, value: Value, path: string) -> (matched: bool)

// Author-time: parse an MCP-style schema (as json) into engine.Type for
// refinement, and into flat spec words for the static operand form.
// Lives in tasks/value/verify.odin, schema side.
```

Node forms:
- Static (`node.flags = 0`): operands `[0]` value node ref, `[1..]` flat spec words.
- Dynamic (`node.flags = 1`): operands `[0]` value node ref, `[1]` schema node ref.

**Static detection and type refinement** (`validate_value_verify`): the `schema` field's authored JSON is *static* when its whole subtree uses only `value.dictionary`, `value.list`, `value.text`, `value.number`, `value.toggle`, `value.null` tasks. Walk the raw `json.Object` to decide. When static: convert the authored schema JSON directly into (a) `engine.Type` — returned as the task's Produced type (the refinement: downstream of a verified impure call, static typing returns) — and (b) the flat spec, stashed for compile by re-deriving it in `compile_value_verify` (compile re-walks the JSON; no state passes between validate and compile, matching every existing task). When dynamic: Produced = `.Any`, compile emits the dynamic form.

Verification failure findings carry exact value paths: root path is `""` rendered as the value itself — use `"$"` for the root and `"$.name"` / `"$.items.2"` style for nested, matching E's path grammar with indexes (`items.2.quantity` — no brackets).

**Injection policy is authoring-layer** (per the feature plan): the engine and compiler get no automatic wrapping; the config builder owns that. Nothing to build here beyond the task itself — state this in `tasks/value/verify.odin`'s header.

- [ ] **Step 1: Write the failing tests**

`tests/verify_test.odin`, fully written out:

1. `test_verify_passes_value_through`: mock host request returns `{"name": "x"}` JSON → codec.json_parse → verify with static schema (object, name string required) → run answers the dictionary, no findings.
2. `test_verify_mismatch_findings_with_paths`: host returns `{"age": "old"}` where schema wants `name` (required string) and `age` number → `.Verification_Failed`; findings exactly: `{path: "$.name", rule: "required"}`, `{path: "$.age", rule: "type", parameters: {expected: "number", actual: "text"}}` in that (sorted-property) order. Mirror the http mock-host pattern from `tests/http_test.odin`.
3. `test_verify_static_output_type_refines`: compile `{"type": "text.length", "value": {"type": "value.get", ...}}`-style downstream consumer of a verified call — a program that only typechecks if verify's output type is the schema's structural type (e.g. `number.sum` over `value.get(verify(...), "age")`); assert `ok`. And the negative: change the static schema's `age` to string → compile reports a type problem (author-time rejection — the feature plan's "downstream typing rejects at author time when the static schema changes").
4. `test_verify_static_form_has_no_schema_nodes`: compile with static schema; walk `program.nodes` and assert no node is the schema's `.Dictionary` root — i.e. the schema dictionary compiled away into operand words (zero per-run schema interpretation, structurally proven). The verify node's flags == 0.
5. `test_verify_dynamic_schema_from_context`: schema read via `context.get` → flags == 1 path; same mismatch produces the identical findings as test 2 (assert deep equality of the two bags).

- [ ] **Step 2: Run, expect failure.**

- [ ] **Step 3: Implement** `engine/spec.odin`, the task file, Kind, Run_Error entry. Rules produced here (`type`, `required`, `schema_invalid`) get default templates in `messages/catalog.odin`:
- `type`: "The {field} must be {expected}, but is {actual}." / negated: "The {field} must not be {expected}."
- `required`: "The {field} is required." / "The {field} must be absent."
- `schema_invalid`: "The verification schema itself is not a valid schema." / (negated: same).

- [ ] **Step 4: Run the suite** — green.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat: value.verify — static pre-flattened checks, dynamic schemas, typed refinement"
```

---

### Task 11: Text kernel primitives — `text.casing`, `text.charset`, `text.trimmed`

**Files:**
- Create: `tasks/text/casing.odin`, `tasks/text/charset.odin`, `tasks/text/trimmed.odin`
- Modify: `engine/program.odin` (Kinds `.Casing`, `.Charset`, `.Trimmed`), `tasks/catalog.odin`
- Modify: `tasks/text/aliases.odin` (charset/casing aliases)
- Test: `tests/text_kernel_test.odin`

**Interfaces:** all three pure, output Toggle, one value operand (Task → Text) plus, where noted, one choice immediate.

- `text.casing(value, casing: choice["upper","lower","title"])` — true when every cased letter conforms; strings with no cased letters answer false (matching Respect's lowercase/uppercase). Title: every word starts uppercase, rest lowercase; words split on spaces.
- `text.charset(value, class: choice["alpha","alphanumeric","digit","hex","base64","punctuation","whitespace","printable","vowel","consonant"])` — true when the text is non-empty and every rune belongs to the class. One primitive, parameterized; classes over ASCII semantics except printable (any non-control rune). base64: A–Z a–z 0–9 + / with optional trailing `=` padding only.
- `text.trimmed(value)` — no leading or trailing whitespace, and text is non-empty.

Aliases declared in `tasks/text/aliases.odin` (one line each): `text.alpha`, `text.alphanumeric`, `text.digit`, `text.hexadecimal`, `text.base64`, `text.punctuation`, `text.whitespace`, `text.printable`, `text.vowel`, `text.consonant` (binding `class`), `text.lowercase`, `text.uppercase`, `text.title_case` (binding `casing`).

- [ ] **Step 1: Failing tests** — `tests/text_kernel_test.odin`: a table-driven test per primitive; each row = (input text, parameter, expected toggle). Rows to cover: empty string (false for charset/casing/trimmed), all-conforming, one violator, padding edge for base64 (`"YQ=="` true, `"=YQ="` false), title casing (`"Hello World"` true, `"Hello world"` false), trimmed (`" x"` false, `"x"` true, `""` false). Use the pure-fold + run pattern from Task 3's test (compile a literal program, run, assert the value).
- [ ] **Step 2: Run, expect unknown-task failures.**
- [ ] **Step 3: Implement** the three files (model: `tasks/value/is_type.odin` — Schema, choice → immediate compile, immediate-range typecheck, rune-loop resolve, `verify_output(.Toggle)`), the Kind entries, registration, aliases.
- [ ] **Step 4: Suite green.**
- [ ] **Step 5: Commit** `feat: text kernel — casing, charset, trimmed with alias layer`

---

### Task 12: Number and date kernel — `number.finite`, `date.parse`, and the derived family

**Files:**
- Create: `tasks/number/finite.odin` (Kind `.Finite`), `tasks/number/sign.odin` (composite), `tasks/value/date_parse.odin` → place as `tasks/text/date_parse.odin`? No — dates arrive as text but the task's domain is dates; the fixed module set has no `date` directory, so: Create `tasks/text/parse_date.odin` with id **`text.parse_date`** (Kind `.Parse_Date`) — the primary operand is text; the disposition table records `date.*` Respect validators as composites/aliases over it.
- Modify: `engine/program.odin`, `tasks/catalog.odin`, `tasks/number/aliases.odin`
- Test: `tests/date_test.odin`, additions to `tests/text_kernel_test.odin`

**Interfaces:**
- `number.finite(value: Task → Number)` → Toggle; false for +Inf/−Inf/NaN. Pure, Kind `.Finite`.
- `number.sign(value)` — composite compiling to `flow.conditional(guard.greater(value, 0), value.text("positive"), flow.conditional(guard.less(value, 0), value.text("negative"), value.text("zero")))`; output Text.
- `text.parse_date(value: Task → Text, fallback?: Task)` → Dictionary (Kind `.Parse_Date`, pure). Parses ISO-8601/RFC-3339 dates: `YYYY-MM-DD` and `YYYY-MM-DDThh:mm:ss[Z|±hh:mm]` via `core:time`'s `rfc3339_to_time_utc` with a date-only pre-normalization (append `T00:00:00Z` when the text is exactly 10 chars shaped `????-??-??`). Output entries, all numbers unless noted: `year, month, day, hour, minute, second, weekday` (0 = Sunday), `timestamp` (Unix seconds), `leap_year` (toggle). Unparseable: resolve to the `fallback` when present, else `.Parse_Failed` (mirror `codec.json_parse`'s fallback contract exactly — see `tasks/codec/json_parse.odin`).
- Derived (aliases/composites declared now, used by the validator catalog):
  - `date.compare` needs no task: `guard.greater(value.get(text.parse_date(a), "timestamp"), value.get(text.parse_date(b), "timestamp"))` — the validator catalog composes it inline.
  - `number.leap_year(value)` — composite: parse not needed; year math `logic.all(number.multiple_of(year, 4), logic.not(logic.all(number.multiple_of(year,100), logic.not(number.multiple_of(year,400)))))`. Simpler and equivalent: `(year%4==0 && year%100!=0) || year%400==0` — build it from multiple_of/not/all/some.

- [ ] **Step 1: Failing tests** — `tests/date_test.odin`: parse `"2024-02-29"` → year 2024, month 2, day 29, leap_year true, weekday 4 (Thursday); parse `"2026-08-08T12:30:00Z"` → hour 12, timestamp equals the known value 1786192200 (compute the expected constant with a one-off `python3 -c "import datetime;print(int(datetime.datetime(2026,8,8,12,30,tzinfo=datetime.timezone.utc).timestamp()))"` during implementation and hard-code it); unparseable without fallback → `.Parse_Failed`; with fallback → fallback value. `number.finite` over a quotient by folded zero is a compile problem already — test finite over a context-fed value at run time instead. `number.sign` folds: literal 3 → "positive".
- [ ] **Step 2–5:** run-fail, implement, suite green, commit `feat: number.finite, number.sign, text.parse_date and the derived date family`.

---

### Task 13: `text.checksum` — Luhn, mod-11, mod-97, Verhoeff

**Files:**
- Create: `tasks/text/checksum.odin` (Kind `.Checksum`)
- Modify: `engine/program.odin`, `tasks/catalog.odin`
- Test: `tests/checksum_test.odin`

**Interfaces:**
- `text.checksum(value: Task → Text, algorithm: choice["luhn","mod11","mod97","verhoeff"])` → Toggle. Pure. Non-digit characters (spaces, hyphens) are stripped before checking; an empty or non-numeric remainder answers false. Operands: `[0]` value node, `[1]` algorithm immediate.
- Algorithms (implement in-file as private procs over a digits slice):
  - `luhn`: double every second digit from the right, subtract 9 when >9, sum % 10 == 0.
  - `mod11`: weighted sum with weights cycling 2..9 from the right over all but the last digit; check digit = 11 − (sum % 11), with 10→"X"? — no: plain mod-11 as used by national ids: valid when the full weighted sum including check digit satisfies `sum % 11 == 0` with weights 1..N from the right. Use the ISBN-10 convention (positions weighted 10..1, last char may be `X` for 10): `text.checksum` keeps `X` (case-insensitive) as a valid final character for mod11 only.
  - `mod97`: the IBAN/ISO 7064 check — move the first four characters to the end, replace letters A–Z with 10–35, big-number mod 97 == 1 (compute mod incrementally digit-by-digit: `remainder = (remainder * 10 + digit) % 97`). Letters are allowed for mod97 only.
  - `verhoeff`: the standard d/p/inv tables (write them out as Odin constants; they are 8×10, 10×10, and 10 entries).
- Test vectors (hard-code in the test): luhn `"79927398713"` true / `"79927398710"` false, `"4532 0151 1283 0366"` (spaces stripped) true; mod11 (ISBN-10) `"0306406152"` true, `"030640615X"`? — `"097522980X"` true, `"0306406153"` false; mod97 (IBAN) `"GB82WEST12345698765432"` true, `"GB82WEST12345698765431"` false; verhoeff `"236"` true (check digit 3 for "23"), `"2363"`? use canonical: append check digit of `"236"` → `"2363"` true? Verify the canonical vectors while implementing (the Wikipedia example: check digit of `"236"` is `3`, so `"2363"` validates true; `"2364"` false) and hard-code them.

- [ ] **Steps:** failing table-driven test → implement → suite green → commit `feat: text.checksum — luhn, mod11, mod97, verhoeff`.

---

### Task 14: List kernel — iteration family and structural predicates

**Files:**
- Create: `tasks/list/map.odin`, `tasks/list/filter.odin`, `tasks/list/each.odin` (Kinds `.Map`, `.Filter`, `.Each`)
- Create: `tasks/list/sorted.odin`, `tasks/list/unique.odin`, `tasks/list/contains_all.odin`, `tasks/list/contains_any.odin` (Kinds `.Sorted`, `.Unique`, `.Contains_All`, `.Contains_Any`)
- Create: `tasks/value/in_set.odin` (Kind `.In_Set`), `tasks/value/empty.odin` (Kind `.Empty`), `tasks/value/not_empty.odin` (composite: `logic.not(value.empty(value))`)
- Modify: `engine/program.odin`, `tasks/catalog.odin`, `tasks/list/aliases.odin`
- Test: `tests/list_kernel_test.odin`

**Interfaces:**
- `list.map(list, callback)` → List; `list.filter(list, callback)` → List (callback must output Toggle at run time, `.Type_Mismatch` otherwise); `list.each(list, callback)` → Toggle (true when every callback output is true; resolves ALL elements — no early exit, so element-wise `validate.rule` callbacks collect all findings). All three push `$callback` frames exactly like `list.reduce` (`tasks/list/reduce.odin` is the model): entries `element` and `index` (no accumulator). All `pure = false` (callback may touch context/effects — same reasoning as reduce).
- `list.sorted(list, direction: choice["ascending","descending"])` → Toggle. Homogeneous numbers or texts; anything else `.Type_Mismatch`. Pure.
- `list.unique(list)` → Toggle (no two elements deep-equal, `equal_values`). Pure.
- `list.contains_all(list, values)` / `list.contains_any(list, values)` → Toggle, deep equality membership. Pure.
- `value.in_set(value, set: Task → List)` → Toggle, deep equality. Pure. Alias `list.contains` = `value.in_set`? No — argument roles differ (`contains(list, needle)` vs `in_set(needle, set)`); declare no alias, the disposition table maps Respect's `in` to `value.in_set` directly.
- `value.empty(value)` → Toggle: true for null, `""`, `[]`, `{}`; false for every number and toggle. Pure. `value.not_empty` composite negates it.

- [ ] **Step 1: Failing tests** — `tests/list_kernel_test.odin`, modeled on the reduce tests in `tests/engine_test.odin`/`tests/workflow_test.odin`: map doubles `[1,2,3]` via `number.sum($callback.element, $callback.element)`; filter keeps evens via `number.even($callback.element)`; each with a `validate.rule` callback over a seeded context list collects one finding per bad element with indexed paths (`items.0…`); sorted/unique/contains_all/contains_any/in_set/empty tables.
- [ ] **Steps 2–5:** run-fail, implement, suite green, commit `feat: list kernel — map, filter, each, sorted, unique, membership, empty`.

---

### Task 15: The validator catalog — breadth via aliases and composites

**Files:**
- Create: `tasks/validate/catalog_text.odin` (composite validators that are regex bindings — as alias declarations where possible, composites where a combinator is needed)
- Create: `tasks/text/aliases_validators.odin` (pure regex aliases of `text.matches`)
- Create: `tasks/text/credit_card.odin`, `tasks/text/iban.odin`, `tasks/text/isbn.odin`, `tasks/text/imei.odin`, `tasks/text/uuid.odin`, `tasks/text/ip.odin`, `tasks/text/email.odin`, `tasks/text/url.odin`, `tasks/text/domain.odin`, `tasks/text/phone.odin`, `tasks/text/postal_code.odin`, `tasks/text/slug.odin`, `tasks/text/semantic_version.odin`, `tasks/text/hex_color.odin`, `tasks/text/json_text.odin`, `tasks/text/country_code.odin`, `tasks/text/currency_code.odin`, `tasks/text/language_code.odin`, `tasks/text/subdivision_code.odin`, `tasks/text/document_numbers.odin` (cpf, cnpj, bsn, nif, nip, pesel)
- Modify: `tasks/catalog.odin`, `messages/catalog.odin` (default + negated template per validator)
- Test: `tests/validator_catalog_test.odin` (fixture-table driven)

**Interfaces & dispositions (every entry is a zero-Kind alias or composite):**

Pure regex aliases of `text.matches` (declared as `schema.Alias` binding `pattern`; anchored `^...$`):

| Alias | Pattern (bind verbatim) |
|---|---|
| `text.uuid` | `^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$` |
| `text.slug` | `^[a-z0-9]+(-[a-z0-9]+)*$` |
| `text.hex_color` | `^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$` |
| `text.semantic_version` | `^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$` |
| `text.mac_address` | `^([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$` |
| `text.email` | `^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$` |
| `text.tld` | `^[A-Za-z]{2,}$` |
| `text.ip_v4` | `^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$` |

(If Odin's `core:text/regex` rejects any construct above — verify with a registration-time compile, which `text.matches`'s validate already performs on every author-time pattern; bound patterns get exercised by the fixture tests — simplify the pattern and note it in the disposition table.)

Composites (each a small compile proc emitting existing kinds — the file lists above; every one follows the `logic.not` composite pattern):

| Composite | Recipe (compile emits exactly this) |
|---|---|
| `text.ip_v6` | charset/structure via regex is impractical in one pattern → composite: `logic.some(text.matches(v, full-form pattern), text.matches(v, compressed pattern))` with the two patterns as constants in the file |
| `text.ip(value, version?: choice["4","6","any"])` | conditional over ip_v4/ip_v6 by bound choice — a composite whose compile switches on the choice and emits the v4, v6, or `logic.some` of both |
| `text.url` | `logic.all(text.matches(v, "^https?://..." scheme+host pattern))` — single-regex composite (alias) unless length checks are wanted; keep as alias binding the pattern `^[A-Za-z][A-Za-z0-9+.-]*://[^\s/?#]+[^\s]*$` |
| `text.domain` | `logic.all(text.matches(v, label pattern), guard.less_or_equal(text.length(v), 253))` |
| `text.credit_card(value, brand?: choice["any","visa","mastercard","amex"])` | `logic.all(text.matches(v, brand pattern), text.checksum(v, "luhn"))`; brand patterns: visa `^4[0-9]{12}([0-9]{3})?$`, mastercard `^(5[1-5][0-9]{14}|2[2-7][0-9]{14})$`, amex `^3[47][0-9]{13}$`, any `^[0-9 -]{12,23}$` |
| `text.iban` | `logic.all(text.matches(v, "^[A-Z]{2}[0-9]{2}[A-Za-z0-9]{11,30}$"), text.checksum(v, "mod97"))` |
| `text.isbn(value, edition?: choice["10","13","any"])` | 10: `logic.all(matches ^[0-9]{9}[0-9Xx]$, checksum mod11)`; 13: `logic.all(matches ^97[89][0-9]{10}$, checksum luhn-13)` — ISBN-13 uses EAN weighting (1,3): add algorithm choice `"ean13"` to `text.checksum` in this task (weights 1/3 alternating, sum % 10 == 0) |
| `text.imei` | `logic.all(text.matches(v, "^[0-9]{15}$"), text.checksum(v, "luhn"))` |
| `text.phone` | `text.matches` alias, pattern `^\+?[0-9 ().-]{7,20}$` |
| `text.postal_code(value, country: choice["US","GB","DE","FR","BR","NL","PL","PT","CA","JP"])` | composite: compile switches the bound/authored country choice to its pattern (US `^[0-9]{5}(-[0-9]{4})?$`, GB `^[A-Za-z]{1,2}[0-9][A-Za-z0-9]? [0-9][A-Za-z]{2}$`, DE `^[0-9]{5}$`, FR `^[0-9]{5}$`, BR `^[0-9]{5}-?[0-9]{3}$`, NL `^[0-9]{4} ?[A-Za-z]{2}$`, PL `^[0-9]{2}-[0-9]{3}$`, PT `^[0-9]{4}-[0-9]{3}$`, CA `^[A-Za-z][0-9][A-Za-z] ?[0-9][A-Za-z][0-9]$`, JP `^[0-9]{3}-?[0-9]{4}$`) and emits one `.Matches` node |
| `text.json` | `logic.not(value.is_type(codec.json_parse(v, fallback: value.null), "null"))`? No — parsed null is legal JSON. Composite instead: new tiny pure Kind is NOT allowed; use `codec.json_parse` with a sentinel fallback dictionary and `logic.not(value.is_type(..., ...))` cannot distinguish. Disposition: implement as alias of a new `codec.json_valid`? — cheaper: `text.json` composite = `flow.conditional(condition: text.trimmed-style precheck?...)`. Decision: add `parses` as a choice-free composite over json_parse with fallback `value.text(" invalid")` and compare `guard.equal` against the sentinel via `logic.not` — emits only existing kinds. Sentinel collision is impossible for valid JSON (a parsed JSON string cannot round-trip to the NUL-prefixed sentinel because the compare is against the fallback *value*, chosen as `" invalid"`), and the recipe is recorded in the disposition table. |
| `text.country_code` / `text.currency_code` / `text.language_code` / `text.subdivision_code` | `value.in_set(v, value.list(...))` composites whose compile emits the full ISO 3166-1 alpha-2 / ISO 4217 / ISO 639-1 / `CC-SUB` shape list. Country and currency lists: embed the full code lists as Odin string constants (249 alpha-2 codes, 180 currency codes, 184 language codes — copy from ISO tables during implementation). Subdivision: shape-only alias of `text.matches` with `^[A-Z]{2}-[A-Z0-9]{1,3}$` (full subdivision data is out of scope; the disposition table records "shape check"). |
| `text.document_numbers.odin` — `text.cpf`, `text.cnpj`, `text.bsn`, `text.nif`, `text.nip`, `text.pesel` | composites: digit-shape regex + weighted checksum. cpf: 11 digits, two mod-11-style check digits (weights 10..2 then 11..2) — these need per-algorithm weights beyond `text.checksum`'s four; implement each as a composite over... they are NOT expressible over the existing kernel. Disposition: extend `text.checksum`'s choice list with `"cpf"`, `"cnpj"`, `"bsn"` (bsn = 9-digit mod-11 variant with last weight −1), `"pesel"` (fixed weights 1,3,7,9 mod 10), `"nip"` (weights 6,5,7,2,3,4,5,6,7 mod 11), `"nif"` (Portuguese: weights 9..2, mod 11, 10/11→0). The parameterized checksum task is exactly the "one primitive, parameterized" the feature plan prescribes; each id is then a composite `logic.all(matches shape, checksum alg)`. |

Every validator in this task also registers its default + negated message templates in `messages/catalog.odin` (rule id = the short validator name: `email`, `uuid`, `iban`, …), e.g. `email`: "The {field} must be a valid email address." / "The {field} must not be an email address."

- [ ] **Step 1: Failing fixture tests** — `tests/validator_catalog_test.odin`: one table `Validator_Fixture :: struct {task: string, extra_fields: string, valid: []string, invalid: []string}`; a loop compiles `{"type": "<task>", "value": {"type": "context.get", ...}, <extra>}` wrapped in `validate.rule`, runs once per sample with the context seeded, and asserts pass/fail plus finding parameters. Minimum three valid + three invalid samples per validator (use canonical samples: `test@example.com`, `GB82WEST12345698765432`, `529711'` style CPF vectors, etc. — collect real vectors during implementation and hard-code).
- [ ] **Step 2–5:** run-fail, implement (aliases first, composites second, checksum extension third), suite green, commit `feat: validator catalog — full breadth via aliases and composites`.

---

### Task 16: The coverage disposition table

**Files:**
- Create: `docs/validator-dispositions.md`
- Test: `tests/disposition_test.odin`

**Interfaces:** the checked-in completeness guarantee. Every validator on the Respect\Validation validators index receives exactly one disposition: `kernel primitive` | `alias` | `composite` | `host-backed` | `rejected (reason)`. No blank cells.

- [ ] **Step 1: Write the table.** Full index with dispositions (implementation column names the exact task id):

| Respect validator | Disposition | Task id / reason |
|---|---|---|
| allOf | composite | `logic.all` |
| alnum | alias | `text.alphanumeric` |
| alpha | alias | `text.alpha` |
| alwaysInvalid | composite | `value.toggle(false)` under `validate.rule` |
| alwaysValid | composite | `value.toggle(true)` |
| anyOf | composite | `logic.some` |
| arrayType / arrayVal | alias | `list.is_list` |
| base | rejected | arbitrary-radix conversion is not a validation the platform serves; `text.checksum`/`text.matches` cover the shipped needs |
| base64 | alias | `text.base64` |
| between | kernel primitive | `guard.between_or_equal` |
| bic | composite | `text.matches` `^[A-Za-z]{4}[A-Za-z]{2}[A-Za-z0-9]{2}([A-Za-z0-9]{3})?$` — declare alias `text.bic` in Task 15's alias file |
| boolType / boolVal | alias | `value.is_toggle` |
| bsn | composite | `text.bsn` |
| callableType | rejected | PHP-runtime introspection; no counterpart in compiled programs |
| callback | rejected | arbitrary host-language callbacks would breach the safety model; `validate.rule` over authored predicates is the platform's answer |
| charset | kernel primitive | `text.charset` |
| cnh | rejected | Brazilian driver-license checksum; out of shipped national-id scope — add as a checksum choice if demanded |
| cnpj | composite | `text.cnpj` |
| consonant | alias | `text.consonant` |
| contains | kernel primitive | `text.contains` (text) / `value.in_set` (lists) |
| containsAny | kernel primitive | `list.contains_any` |
| control | alias | `text.charset` — add class `"control"` (runes < 0x20 or 0x7F) in Task 15 |
| countryCode | composite | `text.country_code` |
| cpf | composite | `text.cpf` |
| creditCard | composite | `text.credit_card` |
| currencyCode | composite | `text.currency_code` |
| date | composite | `text.parse_date` + `validate.rule` |
| dateTime | composite | `text.parse_date` |
| decimal | composite | `logic.not(number.integer(v))` over `number.is_number` |
| digit | alias | `text.digit` |
| directory / exists(file) / file / executable / readable / writable / symbolicLink / uploaded / image / mimetype / extension / size(file) | rejected | filesystem checks live behind the Host boundary; none are part of the serving platform's validation surface. `validate.exists` (service-backed, Task 17) covers the record sense of "exists". |
| domain | composite | `text.domain` |
| each | kernel primitive | `list.each` |
| email | alias | `text.email` |
| endsWith | kernel primitive | `text.ends_with` |
| equals | kernel primitive | `guard.equal` |
| equivalent | rejected | loose PHP `==` semantics have no counterpart in the value model; `guard.equal` is exact |
| even | alias | `number.even` |
| extension | rejected | (see filesystem row) |
| factor | composite | `number.multiple_of(candidate, v)` with roles swapped — record recipe |
| falseVal | composite | `guard.equal(v, value.toggle(false))` |
| fibonacci | rejected | novelty predicate with no product demand; recipe (reduce-based) documented here if ever wanted |
| filterVar | rejected | PHP filter_var passthrough |
| finite | kernel primitive | `number.finite` |
| floatType / floatVal | alias | `number.is_number` |
| graph | alias | `text.charset` class `"printable"` minus space — add class `"graphical"` |
| greaterThan | kernel primitive | `guard.greater` |
| hetu / nfeAccessKey / polishIdCard / portuguesePis etc. | rejected | national documents beyond the shipped set (cpf, cnpj, bsn, nif, nip, pesel); each is one checksum-choice + alias away when demanded |
| hexRgbColor | alias | `text.hex_color` |
| iban | composite | `text.iban` |
| identical | kernel primitive | `guard.equal` (values have no identity distinct from equality) |
| imei | composite | `text.imei` |
| in | kernel primitive | `value.in_set` |
| infinite | composite | `logic.not(number.finite(v))` |
| instance | rejected | PHP-runtime introspection |
| intType / intVal | alias | `number.integer` |
| ip | composite | `text.ip` (v4/v6/any; CIDR: `text.ip_cidr` alias of `text.matches` with the v4-CIDR pattern) |
| isbn | composite | `text.isbn` |
| iterableType | alias | `list.is_list` |
| json | composite | `text.json` |
| key | composite | `dictionary.get` + rule |
| keyExists | composite | `context`/`dictionary` membership: `value.in_set` over dictionary keys is not shipped — recipe: `verify` with required property |
| keySet / keyValue | composite | `value.verify` with a static schema |
| languageCode | composite | `text.language_code` |
| leapDate | composite | `text.parse_date` + `number.leap_year` |
| leapYear | composite | `number.leap_year` |
| length | kernel primitive | `value.length` + `guard.between_or_equal` |
| lessThan | kernel primitive | `guard.less` |
| lowercase | alias | `text.lowercase` |
| luhn | kernel primitive | `text.checksum("luhn")` |
| macAddress | alias | `text.mac_address` |
| max | kernel primitive | `guard.less_or_equal` |
| maxAge / minAge | composite | `text.parse_date` + timestamp arithmetic against a context-supplied `now` (the engine has no clock; hosts seed `$`-free `now` into context — record the recipe) |
| mimetype | rejected | (filesystem row) |
| min | kernel primitive | `guard.greater_or_equal` |
| multiple | kernel primitive | `number.multiple_of` |
| negative | kernel primitive | `number.negative` |
| nif | composite | `text.nif` |
| nip | composite | `text.nip` |
| no | composite | `text.matches` `^(?i)(n|no|nope|not)$`-style; record pattern `^[Nn]([Oo].*)?$` |
| noWhitespace | composite | `logic.not(text.matches(v, "[ \t\r\n]"))` (unanchored) |
| noneOf | composite | `logic.none` |
| not | kernel primitive | `logic.not` + `validate.rule`'s `negated` flag |
| notBlank | composite | `logic.all(value.not_empty(v), text.trimmed-or-nonspace recipe)` — record as `text.not_blank` composite: `logic.not(text.matches(v, "^[ \t\r\n]*$"))` |
| notEmoji | rejected | requires Unicode emoji property tables; out of scope with reason recorded |
| notEmpty | composite | `value.not_empty` |
| notOptional | composite | `value.not_empty` (the platform has no optional wrapper) |
| nullType | alias | `value.is_null` |
| number | alias | `number.is_number` |
| numericVal | composite | `logic.some(number.is_number(v), text-parses-as-number recipe via codec)` — shipped as `number.is_number` disposition with the text case recorded |
| objectType | alias | `dictionary.is_dictionary` |
| odd | composite | `number.odd` |
| oneOf | composite | `logic.some` |
| optional | rejected | PHP null/absent wrapper; the platform expresses optionality in `required` lists |
| perfectSquare | rejected | novelty numeric predicate, no demand |
| pesel | composite | `text.pesel` |
| phone | alias | `text.phone` |
| phpLabel | rejected | PHP identifier rules |
| pis | rejected | (national-document row) |
| positive | kernel primitive | `number.positive` |
| postalCode | composite | `text.postal_code` |
| primeNumber | rejected | novelty numeric predicate |
| printable | alias | `text.printable` |
| property* (attribute) | rejected | PHP object introspection |
| punct | alias | `text.punctuation` |
| regex | kernel primitive | `text.matches` |
| resourceType | rejected | PHP resource introspection |
| roman | composite | `text.matches` `^M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$` — alias `text.roman_numeral` |
| scalarVal | composite | `logic.some(is_toggle, is_number, is_text)` |
| size | rejected | (filesystem row) |
| slug | alias | `text.slug` |
| sorted | kernel primitive | `list.sorted` |
| space | alias | `text.whitespace` |
| startsWith | kernel primitive | `text.starts_with` |
| stringType / stringVal | alias | `text.is_text` |
| subdivisionCode | composite | `text.subdivision_code` |
| subset | kernel primitive | `list.contains_all` (superset roles documented) |
| symbolicLink | rejected | (filesystem row) |
| time | composite | `text.matches` `^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$` — alias `text.time` |
| tld | alias | `text.tld` |
| trueVal | composite | `guard.equal(v, value.toggle(true))` |
| type | kernel primitive | `value.is_type` |
| unique | kernel primitive | `list.unique` |
| uppercase | alias | `text.uppercase` |
| url | alias | `text.url` |
| uuid | alias | `text.uuid` |
| version | alias | `text.semantic_version` |
| videoUrl | rejected | provider-specific URL heuristics; `text.url` + author regex covers it |
| vowel | alias | `text.vowel` |
| when | composite | `flow.conditional` (`required_if`-style conditional rules compose from guard/flow — the feature plan's E) |
| writable | rejected | (filesystem row) |
| yes | composite | `text.matches` `^[Yy]([Ee][Ss])?$` — alias `text.yes`; `text.no` likewise |

Any validator on the live Respect index missing from this table when implementing: add a row (never skip silently) — the test below enforces table integrity, the implementer's review enforces coverage.

- [ ] **Step 2: Integrity test** — `tests/disposition_test.odin`: parse `docs/validator-dispositions.md` at test time (`core:os.read_entire_file`), assert every table row has exactly three cells, the disposition cell is one of the five allowed values (prefix match for `rejected`), every `alias`/`composite`/`kernel primitive` row's task id column names a registered task or alias (`schema.find` / `schema.find_alias` — expose a test hook or iterate `schema.schemas` + `schema.aliases`), and count > 100 rows.
- [ ] **Step 3–4:** implement any alias the table names that Task 15 missed (`text.bic`, `text.roman_numeral`, `text.time`, `text.yes`, `text.no`, `text.not_blank`, `text.ip_cidr`, charset classes `control`/`graphical`), suite green.
- [ ] **Step 5: Commit** `feat: validator disposition table — 100% Respect index coverage, enforced by test`

---

### Task 17: Service-backed validators — batched, host-backed, fail-closed

**Files:**
- Create: `tasks/validate/service.odin` (Kind `.Service_Check`)
- Create: `tasks/validate/dns_resolves.odin` (Kind `.Dns_Resolve`), `tasks/validate/reachable.odin` (Kind `.Reachable`)
- Modify: `engine/host.odin` (service procs), `engine/program.odin` (three Kinds), `engine/resolve.odin` (Run_Error `.Missing_Capability`)
- Modify: `tasks/catalog.odin`, `messages/catalog.odin` (`exists`, `unique`, `references`, `dns_resolves`, `reachable` templates)
- Test: `tests/service_test.odin`

**Interfaces:**

`engine/host.odin` additions (the full host contract of feature-plan section G):

```odin
// One record-service check. rule is "exists" | "unique" | "references";
// parameters carries rule-specific extras (references: {"resource": ..,
// "field": ..}). The host answers per check, in order.
Service_Check :: struct {
	rule:       string,
	field:      string,
	value:      Value,
	parameters: map[string]Value,
}

Host :: struct {
	...
	// Record-service validation, batched: every check in the slice targets
	// the one named resource and MUST be answered by one storage round
	// trip. passed[i] answers checks[i]. ok = false means the host lacks
	// the capability (fail closed).
	service:     proc(user: rawptr, resource: string, checks: []Service_Check) -> (passed: []bool, ok: bool),
	// Does the domain resolve in DNS? ok = false: capability missing.
	dns_resolve: proc(user: rawptr, domain: string) -> (resolved: bool, ok: bool),
	// Does an HTTP HEAD/GET of the URL answer at all? ok = false: capability missing.
	reachable:   proc(user: rawptr, url: string) -> (answered: bool, ok: bool),
}
```

`default_host` leaves all three nil (like `request` today). A nil proc or `ok = false` at run time → `.Missing_Capability` — the fail-closed contract, matching `request.send` on a nil transport (check how `request.send` reports nil transport today — `.Effect_Failed`; keep `.Missing_Capability` distinct and update `request.send` to use it too, documenting the rename in its file).

`validate.service` — Kind `.Service_Check`, impure. **Batching is structural, not an optimization:** one node = one resource = one host call; the rules→program compiler (section H, Task 18's contract doc) and authors group all service rules for a target into one node.

```
input:
  resource  Text_Literal              the target resource name
  checks    Task_List -> Dictionary   one dictionary per check, each built with
                                      value.dictionary: {rule: text, field: text,
                                      path: text, value: any, parameters?: dictionary}
output: Toggle (all checks passed)
```

resolve: resolve every check dictionary, marshal into `[]Service_Check` (temp allocator), one `host.service` call, then per failed check `append_finding(engine, path_i, rule_i, false, parameters_i)`. Output: all passed. Nil/`!ok` → `.Missing_Capability`.

`validate.dns_resolves(value: Task → Text)` → Toggle (Kind `.Dns_Resolve`), `validate.reachable(value: Task → Text)` → Toggle (Kind `.Reachable`) — plain impure predicates; wrap in `validate.rule` for findings, like every other predicate.

- [ ] **Step 1: Failing tests** — `tests/service_test.odin`, mock-host pattern from `tests/http_test.odin`:

1. `test_service_batches_one_call_per_resource`: a `validate.service` node with three checks (`unique` email, `exists` team_id, `references` owner→users.id) against resource `"users"`; mock host counts invocations, asserts `len(checks) == 3`, fails the second → exactly one host call (assert counter == 1), exactly one finding `{path: "team_id", rule: "exists"}`, output false.
2. `test_service_fails_closed_without_capability`: same program on `default_host()` → run error `.Missing_Capability`, zero findings.
3. `test_dns_and_reachable_predicates`: mock host answers; assert toggles and `.Missing_Capability` on nil.

- [ ] **Step 2–4:** run-fail, implement, suite green.
- [ ] **Step 5: Commit** `feat: service-backed validators — batched host contract, fail-closed`

---

### Task 18: The resource-rules contract, round-verification suite, and docs

**Files:**
- Create: `docs/validation.md` (the platform validation guide: findings, rendering, the rule bridge, verify, service checks)
- Create: `docs/resource-rules-contract.md` (feature-plan section H, fixed contract)
- Create: `tests/round_test.odin` (the end-to-end round verification)
- Modify: `README.md` (modules, validate module, verify, findings — the product surface)
- Test: `tests/round_test.odin`

**Interfaces:** none new — this task locks the round.

- [ ] **Step 1: Write `docs/resource-rules-contract.md`** — the fixed integration contract, verbatim commitments from the feature plan: rules are ordinary task compositions attached to field/resource definitions as authored data; they compile to **one validation program per resource**, run before writes; results are finding bags (engine.Finding); service checks batch per resource into single `validate.service` nodes; messages render through the messages package's resolution order. Include one full worked example: a `users` resource with `email` (required, email, unique) and `age` (number, min 18) — the authored rules JSON, the compiled program shape (as a node listing), the finding bag for a failing write, and the rendered sentences. State explicitly: the data-platform plan owns where rules are declared and when programs run; nothing in this contract changes with it.

- [ ] **Step 2: Write the end-to-end round test** (`tests/round_test.odin`) — the feature plan's "Round verification" list, one test per bullet:

1. `test_round_end_to_end_validation_program`: one program over a seeded context record: pure rules (required + min_length on `name`), a checksum validator (`text.cpf` on `document`), a conditional rule (`flow.conditional`-composed `required_if`: `company` required when `is_business`), `list.each` element rules over `items[*].quantity` (min 1), and a batched `unique` service rule — mock host. Assert: the exact finding bag (paths, rules, parameters), deterministic order (document order, then rule order), bail-per-field on `name`, and the rendered messages through field-override + locale-catalog + default resolution (three different rules resolved at three different layers).
2. `test_round_verify_mock_host_wrong_shape`: `value.verify` over a mock `request.get` answering the wrong shape → findings with authored-path provenance (compile with provenance; assert `provenance[failed_node].task == "value.verify"` and the authored path).
3. `test_round_alias_catalog_binary_size`: an aliased catalog program (`number.is_number`, `text.email`, `number.even` combined under `logic.all`) byte-equals its hand-written primitive equivalent (`value.is_type`, `text.matches` + pattern, `number.multiple_of` + 2).
4. `test_round_serving_binary_carries_no_provenance_or_templates`: compile the Task 15 catalog exemplar; assert program bytes contain none of the strings `"The {field}"`, task doc names, or provenance paths (scan `program.bytes` for `"$."` and `"{field}"` absence), and byte-equality with/without the provenance side artifact.
5. `test_round_static_verify_zero_interpretation`: re-assert (round-level) that a static-schema verify program contains no schema dictionary nodes and its verify node has flags == 0, and that a compiled validation program contains no `.Rule` metadata beyond operand words (structural stand-ins for the "zero interpretation" performance assertion, which cannot be timed reliably in CI).

- [ ] **Step 3: Write `docs/validation.md`** — author-facing: the finding shape, the rule bridge with a full example, bail-per-field and ordering semantics, labels/overrides/locales with a rendering example, verify (static vs dynamic, refinement), service-backed rules and batching, the disposition-table pointer.

- [ ] **Step 4: README refresh** — module catalog listing (the "organized product surface"), vocabulary rows for Task/Finding, layout tree with `tasks/`, `messages/`, new docs links.

- [ ] **Step 5: Full suite green; run every example**

```bash
odin test tests
odin build cli -out:bin/ruthless
for f in examples/*.json; do bin/ruthless compile "$f" -o "${f%.json}.rp" && bin/ruthless run "${f%.json}.rp"; done
```

- [ ] **Step 6: Commit** `docs+test: resource-rules contract, round verification suite`

---

## Self-review notes (checked against the feature plan)

- **A** → Tasks 1–2 (rename, modules, dotted ids, catalog listing). Done-when: every task dotted with one canonical home — the placement table is exhaustive over the current catalog.
- **B** → Tasks 4–5 (alias machinery, alias layer, three-hop golden test). Done-when: one declaration per alias ✓; byte-identical golden ✓.
- **C** → Task 6 (provenance stamping, side artifact, failed_node, CLI). Done-when: run error names authored task/path ✓; zero provenance bytes in serving binaries ✓ (byte-equality test).
- **D** → Task 10 (verify static/dynamic, refinement, findings). Injection policy explicitly authoring-layer — out of engine scope, stated in the task header.
- **E** → Tasks 7–9 (finding shape, renderer with full resolution order + locales + labels, rule bridge, bail-per-field, deterministic order). Report convergence keeps rendered messages identical, so it is behavior-neutral for existing tests.
- **F** → Tasks 11–16 (kernel: casing/charset/trimmed/finite/parse_date/checksum/map/filter/each/sorted/unique/contains_all/contains_any/in_set/empty + is_type from Task 3; breadth via aliases/composites; disposition table with integrity test). New Kinds beyond the feature plan's kernel list: none — every breadth validator is an alias or composite; checksum choices extend a parameterized primitive, not the Kind set.
- **G** → Task 17 (host contract, structural batching, fail-closed `.Missing_Capability`).
- **H** → Task 18 (contract doc + round suite).
- Type-consistency: task ids (`value.is_type` kind field `"kind"`, `validate.rule` operand order, `Service_Check` fields) are each defined once in their task's Interfaces block and referenced verbatim afterward.
- Known deviations from the feature plan's letter, with reasons: `text.matches` keeps its name (F named it as the regex primitive); `date.*` ids live as `text.parse_date` + composites because `date` is not in the fixed module set; `number.compare` remains the guard family (F: "exists via guards"). The disposition table records every such mapping.

## Execution

Execute with superpowers:subagent-driven-development: one fresh subagent per task, in order 1→18; the suite must be green at every boundary; commit per task. Tasks 11, 12, 13, 14 are mutually independent after Task 10 and may run as parallel subagents in worktrees if desired — everything else is strictly sequential.
