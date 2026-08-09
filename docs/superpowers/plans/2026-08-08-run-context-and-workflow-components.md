# Run Context and Workflow Components Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the engine a per-run mutable Context, iteration (`reduce`), text/collection/codec/HTTP components (primitive + composite), and a compile-time collapse pass — enough to reproduce the GitHub event-score workflow end to end.

**Architecture:** The engine compiles JSON blueprints (validate → emit) into a flat postorder node table run by a machine. This plan adds: a `Context` (string-keyed Value store) on the Machine plus a callback frame stack; 12 new primitive Kinds with the standard five lifecycle procs each; composite components whose `compile` emits expansions of primitives (no Kind, no runtime); and a collapse pass that folds pure branches into literals before encoding.

**Tech Stack:** Odin (`core:encoding/json`, `core:strings`, `core:strconv`, `core:os/os2`), no external dependencies. Tests via `odin test`.

**Spec:** `docs/superpowers/specs/2026-08-08-run-context-and-workflow-components-design.md` — read it before starting any task.

## Global Constraints

- Naming: one exact name per concept, NO abbreviations. Blueprint component names are lowercase snake_case (`context_get`, `request_send`). Proc names are `<stage>_<domain>_<name>` (e.g. `resolve_collection_reduce`). Specification variables are `specification_<domain>_<name>`.
- `context` is an Odin keyword: the machine's field is `run_context`, the components package under `components/context/` is `package run_context`.
- Reserved context namespace: keys beginning with `"$"` belong to the machine; `"$callback"` is the frame-stack namespace.
- Every component file holds one Specification and its five procs (validate, compile, typecheck, resolve, verify), one file per component, in `components/<domain>/<name>.odin`.
- Every new primitive registers in BOTH tables in `components/catalog.odin` (the runtime catalog is an exhaustive enumerated array — forgetting is a compile error). Composites register ONLY in `specification_catalog`.
- Error messages live in `blueprint/messages.odin` as complete sentences; component code never formats prose.
- All run-time failures return a `Run_Error`; nothing panics.
- Resolution results are `context.temp_allocator`-allocated; values stored into a Context are cloned into the Context's allocator.
- Test commands: `odin test tests && odin test compiler`. Build: `odin build cli -out:bin/ruthless`.
- Commit after every task (repo is initialized in Task 1).

---

### Task 1: Initialize git and baseline

**Files:** none created (repo metadata only)

**Interfaces:**
- Consumes: the existing working tree.
- Produces: a git repository with the current code and the spec/plan committed, tests verified green.

- [ ] **Step 1: Verify the suite passes before touching anything**

Run: `cd /Users/cklmercer/Ruthless/engine && odin test tests && odin test compiler`
Expected: all tests pass. If they do not, STOP and report — the baseline must be green.

- [ ] **Step 2: Initialize the repository and commit the baseline**

```bash
cd /Users/cklmercer/Ruthless/engine
git init
printf 'bin/\n.DS_Store\n' > .gitignore
git add -A
git commit -m "chore: baseline before run-context and workflow components"
```

---

### Task 2: `.Any` becomes bidirectionally assignable

Dynamic context values type as `.Any`; without this task, `sum` (and every
typed input) rejects them at author time and load time. Run-time operand
checks already enforce the contract (`.Type_Mismatch`), so the static
gates loosen for `.Any` actuals only.

**Files:**
- Modify: `machine/type.odin` (`assignable`)
- Modify: `machine/typecheck.odin` (all five operand helpers)
- Test: `compiler/compiler_test.odin` (append), `tests/machine_test.odin` (append)

**Interfaces:**
- Consumes: `machine.assignable(expected, actual: Type) -> bool`, the `typecheck_*_operand*` helpers.
- Produces: the same signatures; `.Any` actuals now pass both. Every later task relies on this.

- [ ] **Step 1: Write the failing tests**

Append to `compiler/compiler_test.odin` (match the file's existing test style — it compiles JSON source and inspects report/program):

```odin
@(test)
any_actual_feeds_typed_input :: proc(test: ^testing.T) {
	// sequence outputs .Any when its steps disagree; sum must accept it.
	source := `{
		"type": "sum",
		"left": {"type": "conditional",
			"condition": {"type": "boolean", "value": true},
			"on_pass": {"type": "number", "value": 2},
			"on_fail": {"type": "string", "value": "x"}},
		"right": {"type": "number", "value": 3}
	}`
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "an .Any actual must satisfy a number input at author time")
	defer machine.destroy(&program)

	value, run_error := machine.run(&program, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 5)
}
```

Append to `tests/machine_test.odin` a load-time check (hand-built program where a `.Any`-typed node feeds `sum` — `Sequence` with mixed children types as the last step's type; simplest is an empty-pool `Sequence` which types `.Null`… instead use `Conditional` with diverging branches):

```odin
@(test)
typecheck_accepts_any_operand :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 6)
	nodes[0] = {kind = .Boolean, a = 1}
	nodes[1] = {kind = .Number, value = 2}
	nodes[2] = {kind = .String, a = 0}
	nodes[3] = {kind = .Conditional, a = 0, b = 1, c = 2} // types .Any
	nodes[4] = {kind = .Number, value = 3}
	nodes[5] = {kind = .Sum, a = 3, b = 4}
	strings_table := make([]string, 1)
	strings_table[0] = strings.clone("x")
	program := machine.Program{root = 5, nodes = nodes, children = make([]u32, 0), strings = strings_table}
	defer machine.destroy(&program)
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.None)
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `odin test compiler && odin test tests`
Expected: the two new tests FAIL (must-produce validation error / `.Type_Error`).

- [ ] **Step 3: Loosen the static gates**

In `machine/type.odin`, `assignable`, insert directly after the `expected.kind == .Any` early return:

```odin
	if actual.kind == .Any {
		// A dynamic value (context, parsed JSON, host answers) may flow into
		// any input; the run-time operand checks enforce the contract when
		// the value actually arrives.
		return true
	}
```

In `machine/typecheck.odin`, every kind comparison in the five helpers accepts `.Any`. Example for `typecheck_number_operands` — apply the same pattern to `typecheck_string_operands`, `typecheck_number_operand`, `typecheck_number_operand_trio`, and `typecheck_boolean_children`:

```odin
	if !acceptable(types[node.a], .Number) || !acceptable(types[node.b], .Number) {
		return .Type_Error
	}
```

with one new private helper at the bottom of the file:

```odin
// A load-time operand check passes when the child's type matches or is
// .Any — dynamic values are re-checked at run time by the resolve helpers.
@(private)
acceptable :: proc(type: Type, wanted: Type_Kind) -> bool {
	return type.kind == wanted || type.kind == .Any
}
```

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL tests pass. If an existing test asserted that an `.Any` actual is rejected (search `compiler_test.odin` for must-produce assertions on mixed/`.Any` children), update that test to the new expectation: compilation succeeds and the mismatch surfaces at run time as `.Type_Mismatch`.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: .Any actuals satisfy typed inputs; run time enforces"
```

---

### Task 3: New Kinds, Run_Errors, purity flag, reference layouts, format version

Pure plumbing: every enum/table the later tasks hang components on. After
this task the engine still runs exactly as before (new kinds are
registered as empty = invalid).

**Files:**
- Modify: `machine/program.odin` (Kind, node-meaning comment, `Reference_Layout` + table)
- Modify: `machine/resolve.odin` (Run_Error)
- Modify: `machine/catalog.odin` (`Component_Runtime.pure`)
- Modify: `machine/format.odin` (FORMAT_VERSION)
- Modify: `components/catalog.odin` (flag existing entries, placeholder new entries)
- Test: `tests/machine_test.odin` (append)

**Interfaces:**
- Produces (every later task consumes these):
  - `machine.Kind` gains: `Context_Get, Context_Set, Context_Exists, Context_Type, Reduce, Get, Replace, Request_Send, Header_Get, Header_Set, Json_Parse, Json_Print` (appended after `Guard`, in exactly this order — Kind numbering is the binary format).
  - `machine.Run_Error` gains: `Missing_Context, Reserved_Key, Parse_Failed`.
  - `machine.Component_Runtime` gains field `pure: bool`.
  - `machine.Reference_Layout` enum + `machine.reference_layouts: [Kind]Reference_Layout`.
  - `machine.FORMAT_VERSION == 3`.

- [ ] **Step 1: Write the failing test**

Append to `tests/machine_test.odin`:

```odin
@(test)
format_version_is_three :: proc(test: ^testing.T) {
	testing.expect_value(test, machine.FORMAT_VERSION, u16(3))
}

@(test)
unregistered_new_kind_is_rejected :: proc(test: ^testing.T) {
	nodes := make([]machine.Node, 1)
	nodes[0] = {kind = .Reduce} // no runtime registered yet
	program := machine.Program{root = 0, nodes = nodes, children = make([]u32, 0), strings = make([]string, 0)}
	defer machine.destroy(&program)
	testing.expect_value(test, machine.typecheck(program), machine.Load_Error.Invalid_Kind)
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test tests`
Expected: FAIL — `.Reduce` and `FORMAT_VERSION` don't exist (compile error is the failure mode here; that counts).

- [ ] **Step 3: Implement**

`machine/program.odin` — append to `Kind` after `Guard`:

```odin
	Context_Get,
	Context_Set,
	Context_Exists,
	Context_Type,
	Reduce,
	Get,
	Replace,
	Request_Send,
	Header_Get,
	Header_Set,
	Json_Parse,
	Json_Print,
```

Extend the node-meaning comment above `Node`:

```odin
//   Context_Get                      a = key node, b = fallback node (NIL_INDEX if absent)
//   Context_Set                      a = key node, b = value node
//   Context_Exists/Context_Type      a = key node
//   Reduce                           a = list node, b = initial node, c = callback node
//   Get                              a = value node, b = path node, c = fallback node (NIL_INDEX if absent)
//   Replace                          a = text, b = match, c = replacement (operand nodes); value = 1 to replace all
//   Request_Send                     a = request node
//   Header_Get                       a = message node, b = name node, c = fallback node (NIL_INDEX if absent)
//   Header_Set                       a = message node, b = name node, c = value node
//   Json_Parse                       a = text node, b = fallback node (NIL_INDEX if absent)
//   Json_Print                       a = value node
```

Add at the bottom of `machine/program.odin`:

```odin
// Which of a/b/c a node uses as child-node references, per kind — the
// collapse pass and any future tooling walk programs through this table
// instead of re-encoding the comment above.
Reference_Layout :: enum u8 {
	Leaf, // no node references (literals; log and string use a as data)
	One, // a = node (b/c data or unused)
	Two, // a, b = nodes
	Three, // a, b, c = nodes
	One_Optional, // a = node, b = optional node (NIL_INDEX when absent)
	Two_Optional, // a, b = nodes, c = optional node (NIL_INDEX when absent)
	Pool, // a = child pool offset, b = count
	Pair_Pool, // a = child pool offset, b = entry count (2*b indices)
}

reference_layouts := [Kind]Reference_Layout {
	.Invalid          = .Leaf,
	.Noop             = .Leaf,
	.Null             = .Leaf,
	.Boolean          = .Leaf,
	.Number           = .Leaf,
	.String           = .Leaf,
	.Array            = .Pool,
	.Object           = .Pair_Pool,
	.Sum              = .Two,
	.Product          = .Two,
	.Quotient         = .Two,
	.Remainder        = .Two,
	.Equals           = .Two,
	.Greater          = .Two,
	.All              = .Pool,
	.Some             = .Pool,
	.None             = .Pool,
	.Log              = .Leaf,
	.Sequence         = .Pool,
	.Conditional      = .Two_Optional,
	.Random           = .Two,
	.Greater_Or_Equal = .Two,
	.Less             = .Two,
	.Less_Or_Equal    = .Two,
	.Between          = .Three,
	.Between_Or_Equal = .Three,
	.Is_Null          = .One,
	.Is_Boolean       = .One,
	.Is_Number        = .One,
	.Is_String        = .One,
	.Is_Array         = .One,
	.Is_Object        = .One,
	.Is_Any           = .One,
	.Positive         = .One,
	.Negative         = .One,
	.Integer          = .One,
	.Divisible        = .Two,
	.Contains         = .Two,
	.Starts_With      = .Two,
	.Ends_With        = .Two,
	.Matches          = .One, // b = pattern string index (data)
	.Length           = .One,
	.Guard            = .One, // b = message string index (data)
	.Context_Get      = .One_Optional,
	.Context_Set      = .Two,
	.Context_Exists   = .One,
	.Context_Type     = .One,
	.Reduce           = .Three,
	.Get              = .Two_Optional,
	.Replace          = .Three,
	.Request_Send     = .One,
	.Header_Get       = .Two_Optional,
	.Header_Set       = .Three,
	.Json_Parse       = .One_Optional,
	.Json_Print       = .One,
}
```

(Cross-check every EXISTING kind's layout against the a/b/c comment in the file before committing — the table above was derived from it; the file is the source of truth.)

`machine/resolve.odin` — append to `Run_Error`:

```odin
	Missing_Context, // a context component ran on a machine with no run context
	Reserved_Key, // context_set on a "$"-prefixed key
	Parse_Failed, // json_parse on unparseable text, with no fallback
```

`machine/catalog.odin` — add the field:

```odin
	// pure marks a component the collapse pass may pre-calculate at compile
	// time: same inputs, same output, no host, no context.
	pure:      bool,
```

`machine/format.odin`: `FORMAT_VERSION: u16 : 3`.

`components/catalog.odin` — extend `runtime_catalog`:
- Append `, true` inside every existing pure entry's braces and `, false` for `.Log`, `.Random` (those two call the host). Everything currently registered except `Log` and `Random` is pure.
- Append placeholder entries for all 12 new kinds so the exhaustive array still compiles: `.Context_Get = {}` … `.Json_Print = {}` (each later task replaces its own).

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass (the two new tests included).

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: kinds, run errors, purity flags, reference layouts, format v3"
```

---

### Task 4: destroy_value, Context, Machine lifecycle

**Files:**
- Modify: `machine/value.odin` (`destroy_value`, `type_name_of`)
- Create: `machine/context.odin`
- Modify: `machine/machine.odin` (Machine fields, run_program lifecycle)
- Test: create `tests/context_test.odin`

**Interfaces:**
- Consumes: `machine.Value`, `clone_value`.
- Produces:
  - `machine.destroy_value(value: Value, allocator := context.allocator)`
  - `machine.type_name_of(value: Value) -> string` — `"null" | "boolean" | "number" | "string" | "array" | "object"`
  - `machine.Context :: struct{allocator: runtime.Allocator, entries: map[string]Value}`
  - `machine.make_context(allocator := context.allocator) -> Context`
  - `machine.destroy_context(run_context: ^Context)`
  - `machine.store(run_context: ^Context, key: string, value: Value)` — deep-copies, replaces and frees any previous value
  - `machine.Callback_Frame :: struct{accumulator, element: Value, index: f64}`
  - `machine.Machine` gains `run_context: ^Context` and `frames: [dynamic]Callback_Frame`
  - `machine.RESERVED_PREFIX :: "$"`, `machine.CALLBACK_NAMESPACE :: "$callback"`
  - `run_program` now creates a fresh context per run and destroys it after; `run_machine` uses whatever `machine.run_context` holds (nil allowed — context components then error `.Missing_Context`).

- [ ] **Step 1: Write the failing tests**

Create `tests/context_test.odin`:

```odin
package tests

// Context lifecycle: values are deep-copied in, replaced values are freed,
// and destroy releases everything. Uses the tracking allocator to prove
// nothing leaks.

import "core:mem"
import "core:testing"

import "../components"
import "../machine"

_ :: components

@(test)
context_stores_deep_copies :: proc(test: ^testing.T) {
	run_context := machine.make_context()
	defer machine.destroy_context(&run_context)

	elements := make([]machine.Value, 2, context.temp_allocator)
	elements[0] = f64(1)
	elements[1] = "hello"
	machine.store(&run_context, "items", elements)

	stored, present := run_context.entries["items"]
	testing.expect(test, present, "stored key must be present")
	stored_elements := stored.([]machine.Value)
	testing.expect_value(test, stored_elements[1].(string), "hello")
}

@(test)
context_replaces_without_leaking :: proc(test: ^testing.T) {
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, context.allocator)
	defer mem.tracking_allocator_destroy(&tracker)

	{
		context.allocator = mem.tracking_allocator(&tracker)
		run_context := machine.make_context()
		machine.store(&run_context, "greeting", machine.Value("first"))
		machine.store(&run_context, "greeting", machine.Value("second"))
		testing.expect_value(test, run_context.entries["greeting"].(string), "second")
		machine.destroy_context(&run_context)
	}
	testing.expect_value(test, len(tracker.allocation_map), 0)
}

@(test)
type_name_of_names_every_variant :: proc(test: ^testing.T) {
	testing.expect_value(test, machine.type_name_of(nil), "null")
	testing.expect_value(test, machine.type_name_of(machine.Value(true)), "boolean")
	testing.expect_value(test, machine.type_name_of(machine.Value(f64(1))), "number")
	testing.expect_value(test, machine.type_name_of(machine.Value("x")), "string")
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test tests`
Expected: FAIL (compile error — `make_context` undefined).

- [ ] **Step 3: Implement**

Append to `machine/value.odin`:

```odin
// Frees a value clone_value produced with the given allocator.
destroy_value :: proc(value: Value, allocator := context.allocator) {
	switch container in value {
	case bool:
	case f64:
	case string:
		delete(container, allocator)
	case []Value:
		for element in container {
			destroy_value(element, allocator)
		}
		delete(container, allocator)
	case map[string]Value:
		for name, element in container {
			delete(name, allocator)
			destroy_value(element, allocator)
		}
		delete(container)
	}
}

// The standard JSON name of a value's run-time type; context_type speaks
// these, and "missing" (spoken there, never here) completes the set.
type_name_of :: proc(value: Value) -> string {
	switch _ in value {
	case bool:
		return "boolean"
	case f64:
		return "number"
	case string:
		return "string"
	case []Value:
		return "array"
	case map[string]Value:
		return "object"
	}
	return "null"
}
```

Create `machine/context.odin`:

```odin
package machine

// The run Context: shared, mutable, string-keyed state a program — or a
// middleware pipeline of programs — reads and writes through the context
// components. run_program gives every run a fresh context and destroys it
// afterward; a pipeline owner instead creates one Context, seeds it, runs
// several programs against it, and destroys it once at the end.
//
// Keys beginning with RESERVED_PREFIX belong to the machine. The
// CALLBACK_NAMESPACE is virtual: it is never stored here — reads resolve
// against the machine's callback frame stack (see lookup_callback).

import "base:runtime"
import "core:strings"

RESERVED_PREFIX :: "$"
CALLBACK_NAMESPACE :: "$callback"

Context :: struct {
	allocator: runtime.Allocator,
	entries:   map[string]Value,
}

make_context :: proc(allocator := context.allocator) -> Context {
	return {allocator = allocator, entries = make(map[string]Value, allocator = allocator)}
}

destroy_context :: proc(run_context: ^Context) {
	for name, value in run_context.entries {
		delete(name, run_context.allocator)
		destroy_value(value, run_context.allocator)
	}
	delete(run_context.entries)
	run_context^ = {}
}

// Stores a deep copy of value under key, replacing (and freeing) any
// previous value. The reserved-namespace check is the caller's job —
// context_set enforces it with a Run_Error; hosts seeding a context may
// store what they like.
store :: proc(run_context: ^Context, key: string, value: Value) {
	if previous, present := run_context.entries[key]; present {
		destroy_value(previous, run_context.allocator)
		run_context.entries[key] = clone_value(value, run_context.allocator)
		return
	}
	run_context.entries[strings.clone(key, run_context.allocator)] = clone_value(value, run_context.allocator)
}

// One reduce iteration's loop state. reduce pushes a frame per element and
// pops it in a defer, so nesting stacks and no error path leaks a frame.
Callback_Frame :: struct {
	accumulator: Value,
	element:     Value,
	index:       f64,
}

// Resolves a "$callback..." key against the frame stack: "$callback.element"
// reads the top frame, and every ".parent" segment hops one frame outward.
// found is false outside any callback, past the outermost frame, or for a
// segment the namespace does not define.
lookup_callback :: proc(machine: ^Machine, key: string) -> (value: Value, found: bool) {
	if len(machine.frames) == 0 || !strings.has_prefix(key, CALLBACK_NAMESPACE) {
		return nil, false
	}
	rest := key[len(CALLBACK_NAMESPACE):]
	depth := len(machine.frames) - 1
	for strings.has_prefix(rest, ".parent") {
		rest = rest[len(".parent"):]
		depth -= 1
		if depth < 0 {
			return nil, false
		}
	}
	frame := machine.frames[depth]
	switch rest {
	case ".accumulator":
		return frame.accumulator, true
	case ".element":
		return frame.element, true
	case ".index":
		return frame.index, true
	}
	return nil, false
}
```

In `machine/machine.odin`, replace the `Machine` struct and `run_program`:

```odin
Machine :: struct {
	program:     ^Program,
	host:        Host,
	run_context: ^Context, // nil is allowed: context components then fail with .Missing_Context
	frames:      [dynamic]Callback_Frame, // the $callback stack; reduce pushes and pops
}
```

```odin
run_program :: proc(program: ^Program, host: Host) -> (result: Value, error: Run_Error) {
	fresh := make_context()
	defer destroy_context(&fresh)
	machine := Machine {
		program     = program,
		host        = host,
		run_context = &fresh,
	}
	defer delete(machine.frames)
	return run_machine(&machine)
}
```

(`run_machine` is unchanged: it runs with whatever context and frames the machine carries — that is the middleware entry point.)

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: run context, callback frames, value destroy/type-name"
```

---

### Task 5: The context components

Four primitives in `components/context/` (**`package run_context`** — the
directory keeps the concept's name; the package dodges the Odin keyword).

**Files:**
- Create: `components/context/get.odin`, `components/context/set.odin`, `components/context/exists.odin`, `components/context/type.odin`
- Modify: `components/catalog.odin` (import + both tables), `blueprint/messages.odin` (`report_reserved_key`)
- Test: `compiler/context_test.odin` (create)

**Interfaces:**
- Consumes: Task 3 Kinds/Run_Errors, Task 4 `machine.store`, `machine.lookup_callback`, `machine.type_name_of`, `machine.RESERVED_PREFIX`.
- Produces: blueprint components `context_get(key, fallback?)`, `context_set(key, value)`, `context_exists(key)`, `context_type(key)`; procs `validate_context_get` etc.; `blueprint.report_reserved_key(report, path, component, key)`.

- [ ] **Step 1: Write the failing tests**

Create `compiler/context_test.odin`:

```odin
package compiler

// The context components, end to end: compile JSON, run, inspect.

import "core:strings"
import "core:testing"

import "../machine"

@(private = "file")
run_source :: proc(test: ^testing.T, source: string) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "blueprint must compile")
	if !ok {
		for problem in report.problems {
			testing.logf(test, "%s: %s", problem.path, problem.message)
		}
		return nil, .Invalid_Node
	}
	defer machine.destroy(&program)
	return machine.run(&program, machine.Host{})
}

@(test)
context_set_then_get_round_trips :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "string", "value": "greeting"},
				"value": {"type": "string", "value": "hello"}},
			{"type": "context_get", "key": {"type": "string", "value": "greeting"}}
		]}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "hello")
}

@(test)
context_get_missing_key_resolves_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "context_get",
		"key": {"type": "string", "value": "absent"},
		"fallback": {"type": "number", "value": 7}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 7)

	bare, bare_error := run_source(test, `{
		"type": "context_get", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, bare_error, machine.Run_Error.None)
	testing.expect(test, bare == nil, "a missing key without fallback is null")
}

@(test)
context_set_rejects_static_reserved_key :: proc(test: ^testing.T) {
	source := `{
		"type": "context_set",
		"key": {"type": "string", "value": "$callback.element"},
		"value": {"type": "number", "value": 1}}`
	_, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, !ok, "a static reserved key must fail validation")
	found := false
	for problem in report.problems {
		if strings.contains(problem.message, "reserved") {
			found = true
		}
	}
	testing.expect(test, found, "the problem must mention the reserved namespace")
}

@(test)
context_set_rejects_computed_reserved_key_at_run_time :: proc(test: ^testing.T) {
	// The key is computed (a conditional), so validation cannot see it;
	// the machine catches it while running.
	_, run_error := run_source(test, `{
		"type": "context_set",
		"key": {"type": "conditional",
			"condition": {"type": "boolean", "value": true},
			"on_pass": {"type": "string", "value": "$sneaky"},
			"on_fail": {"type": "string", "value": "fine"}},
		"value": {"type": "number", "value": 1}}`)
	testing.expect_value(test, run_error, machine.Run_Error.Reserved_Key)
}

@(test)
context_exists_and_type_answer :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "sequence", "steps": [
			{"type": "context_set",
				"key": {"type": "string", "value": "count"},
				"value": {"type": "number", "value": 3}},
			{"type": "context_type", "key": {"type": "string", "value": "count"}}
		]}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "number")

	missing, missing_error := run_source(test, `{
		"type": "context_type", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, missing_error, machine.Run_Error.None)
	testing.expect_value(test, missing.(string), "missing")

	absent, absent_error := run_source(test, `{
		"type": "context_exists", "key": {"type": "string", "value": "absent"}}`)
	testing.expect_value(test, absent_error, machine.Run_Error.None)
	testing.expect_value(test, absent.(bool), false)
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `context_get` is an unknown component.

- [ ] **Step 3: Implement the four components**

Create `components/context/get.odin`:

```odin
package run_context

// context_get — key: string component, fallback?: any component — reads the
// value stored under key in the run context. "$callback..." keys read the
// machine's callback frame stack instead of the map. A missing key resolves
// the fallback, or null without one. node.a = key, node.b = fallback.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_get := blueprint.Specification {
	id          = .Context_Get,
	name        = "context_get",
	description = "Reads the value stored under a key in the run context.",
	input       = {
		{name = "key", description = "The key to read.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the key is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_context_get,
	compile     = compile_context_get,
}

validate_context_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_get)
	return {type = {kind = .Any}}
}

compile_context_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_context_get.id, a = key, b = fallback})
}

typecheck_context_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_key_with_optional(program, node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_context_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		if value, found := machine.lookup_callback(running_machine, key); found {
			return value, .None
		}
		return resolve_context_missing(running_machine, node.b)
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	if value, present := running_machine.run_context.entries[key]; present {
		return value, .None
	}
	return resolve_context_missing(running_machine, node.b)
}

@(private)
resolve_context_missing :: proc(running_machine: ^machine.Machine, fallback: u32) -> (result: machine.Value, error: machine.Run_Error) {
	if fallback == machine.NIL_INDEX {
		return nil, .None
	}
	return machine.resolve(running_machine, fallback)
}

verify_context_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Add the shared typecheck helper to `machine/typecheck.odin` (used by `context_get` and `json_parse`):

```odin
// a = required string-producing node, b = optional node (NIL_INDEX allowed).
typecheck_string_key_with_optional :: proc(program: Program, node: Node, index: u32, types: []Type) -> Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if !acceptable(types[node.a], .String) {
		return .Type_Error
	}
	if node.b != NIL_INDEX && node.b >= index {
		return .Invalid_Child
	}
	return .None
}
```

Create `components/context/set.odin`:

```odin
package run_context

// context_set — key: string component, value: any component — deep-copies
// the value into the run context under key and outputs the value, so it
// composes inside sequences. Keys in the reserved "$" namespace are
// rejected: at author time when the key is a string literal, at run time
// when it is computed. node.a = key, node.b = value.

import "core:encoding/json"
import "core:fmt"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_set := blueprint.Specification {
	id          = .Context_Set,
	name        = "context_set",
	description = "Stores a value in the run context and outputs it.",
	input       = {
		{name = "key", description = "The key to store under.", shape = .Component, produces = {kind = .String}},
		{name = "value", description = "The component whose output is stored.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Any},
	validate    = validate_context_set,
	compile     = compile_context_set,
}

validate_context_set :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_set)
	// A string-literal key can be checked against the reserved namespace
	// right now; computed keys are checked by the machine at run time.
	if key_value, has_key := object["key"]; has_key {
		if key_object, is_object := key_value.(json.Object); is_object {
			if type_text, type_is_text := key_object["type"].(json.String); type_is_text && string(type_text) == "string" {
				if literal, literal_is_text := key_object["value"].(json.String); literal_is_text && strings.has_prefix(string(literal), machine.RESERVED_PREFIX) {
					blueprint.report_reserved_key(report, fmt.tprintf("%s.key", path), specification_context_set.name, string(literal))
				}
			}
		}
	}
	return {type = {kind = .Any}}
}

compile_context_set :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_context_set.id, a = key, b = value})
}

typecheck_context_set :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .String && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_context_set :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		return nil, .Reserved_Key
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	value := machine.resolve(running_machine, node.b) or_return
	machine.store(running_machine.run_context, key, value)
	return value, .None
}

verify_context_set :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Create `components/context/exists.odin`:

```odin
package run_context

// context_exists — key: string component — outputs whether the key is
// present: in the callback frame stack for "$callback..." keys, in the run
// context otherwise. node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_exists := blueprint.Specification {
	id          = .Context_Exists,
	name        = "context_exists",
	description = "Outputs whether a key is present in the run context.",
	input       = {{name = "key", description = "The key to look for.", shape = .Component, produces = {kind = .String}}},
	output      = {kind = .Boolean},
	validate    = validate_context_exists,
	compile     = compile_context_exists,
}

validate_context_exists :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_exists)
	return {type = {kind = .Boolean}}
}

compile_context_exists :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	return blueprint.push(builder, {kind = specification_context_exists.id, a = key})
}

typecheck_context_exists :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .String && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Boolean}
	return .None
}

resolve_context_exists :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		_, found := machine.lookup_callback(running_machine, key)
		return found, .None
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	_, present := running_machine.run_context.entries[key]
	return present, .None
}

verify_context_exists :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Boolean)
}
```

Create `components/context/type.odin`:

```odin
package run_context

// context_type — key: string component — outputs the stored value's type as
// a string: "missing", "null", "boolean", "number", "string", "array", or
// "object". The safe companion to context_get when null is ambiguous.
// node.a = key.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_context_type := blueprint.Specification {
	id          = .Context_Type,
	name        = "context_type",
	description = "Outputs the type name of the value stored under a key.",
	input       = {{name = "key", description = "The key to examine.", shape = .Component, produces = {kind = .String}}},
	output      = {kind = .String},
	validate    = validate_context_type,
	compile     = compile_context_type,
}

validate_context_type :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_context_type)
	return {type = {kind = .String}}
}

compile_context_type :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	key := blueprint.emit_field(builder, object, "key")
	return blueprint.push(builder, {kind = specification_context_type.id, a = key})
}

typecheck_context_type :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .String && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .String}
	return .None
}

resolve_context_type :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	key := machine.resolve_string_operand(running_machine, node.a) or_return
	if strings.has_prefix(key, machine.RESERVED_PREFIX) {
		value, found := machine.lookup_callback(running_machine, key)
		if !found {
			return "missing", .None
		}
		return machine.type_name_of(value), .None
	}
	if running_machine.run_context == nil {
		return nil, .Missing_Context
	}
	value, present := running_machine.run_context.entries[key]
	if !present {
		return "missing", .None
	}
	return machine.type_name_of(value), .None
}

verify_context_type :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
```

Add to `blueprint/messages.odin`:

```odin
report_reserved_key :: proc(report: ^Report, path: string, component: string, key: string) {
	problem(report, path, "The %q key of %q is reserved: keys beginning with \"$\" belong to the machine.", key, component)
}
```

Register in `components/catalog.odin`:
- Import: `import run_context "context"` (binds as `run_context` — that is the package name).
- Runtime entries (replace the placeholders):

```odin
	.Context_Get    = {run_context.typecheck_context_get, run_context.resolve_context_get, run_context.verify_context_get, false},
	.Context_Set    = {run_context.typecheck_context_set, run_context.resolve_context_set, run_context.verify_context_set, false},
	.Context_Exists = {run_context.typecheck_context_exists, run_context.resolve_context_exists, run_context.verify_context_exists, false},
	.Context_Type   = {run_context.typecheck_context_type, run_context.resolve_context_type, run_context.verify_context_type, false},
```

- Specification entries appended to `specification_catalog`: `run_context.specification_context_get`, `run_context.specification_context_set`, `run_context.specification_context_exists`, `run_context.specification_context_type`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: context_get/set/exists/type components"
```

---

### Task 6: `get` — path access into any value

**Files:**
- Create: `components/collection/get.odin`
- Modify: `components/catalog.odin`
- Test: `compiler/collection_test.odin` (create)

**Interfaces:**
- Consumes: Task 3 `.Get` Kind.
- Produces: blueprint component `get(value, path, fallback?)` outputting `.Any`. `path` is a dot-notation string (`"body.0.type"`) or an array of string/number segments (for keys containing dots). Node: a = value, b = path, c = fallback | NIL_INDEX.

- [ ] **Step 1: Write the failing tests**

Create `compiler/collection_test.odin` (reuse the `run_source` helper — it is `@(private = "file")` in `context_test.odin`, so repeat it here with the same body under `@(private = "file")`):

```odin
package compiler

// get (path access) and, later in this file, replace and reduce.

import "core:testing"

import "../machine"

@(private = "file")
run_source :: proc(test: ^testing.T, source: string) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "blueprint must compile")
	if !ok {
		for problem in report.problems {
			testing.logf(test, "%s: %s", problem.path, problem.message)
		}
		return nil, .Invalid_Node
	}
	defer machine.destroy(&program)
	return machine.run(&program, machine.Host{})
}

@(test)
get_walks_objects_and_arrays :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {
			"items": {"type": "array", "items": [
				{"type": "number", "value": 10},
				{"type": "object", "entries": {"name": {"type": "string", "value": "found"}}}
			]}}},
		"path": {"type": "string", "value": "items.1.name"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "found")
}

@(test)
get_misses_resolve_fallback_then_null :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {"present": {"type": "number", "value": 1}}},
		"path": {"type": "string", "value": "absent.deeper"},
		"fallback": {"type": "string", "value": "safe"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	bare, bare_error := run_source(test, `{
		"type": "get",
		"value": {"type": "number", "value": 5},
		"path": {"type": "string", "value": "anything"}}`)
	testing.expect_value(test, bare_error, machine.Run_Error.None)
	testing.expect(test, bare == nil, "a miss without fallback is null")
}

@(test)
get_accepts_segment_arrays_for_dotted_keys :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "object", "entries": {"weird.key": {"type": "number", "value": 9}}},
		"path": {"type": "array", "items": [{"type": "string", "value": "weird.key"}]}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 9)
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `get` unknown.

- [ ] **Step 3: Implement**

Create `components/collection/get.odin`:

```odin
package collection

// get — value: any component, path: string or array component, fallback?:
// any component — walks a dot-notation path ("body.0.type") or an array of
// string/number segments (for keys that contain dots) into the value.
// Object steps take string segments; array steps take numeric segments
// (or numeric text). Any miss along the way — wrong shape, absent key,
// index out of bounds — resolves the fallback, or null without one:
// misses are data, and the guard components verify. node.a = value,
// node.b = path, node.c = fallback.

import "core:encoding/json"
import "core:strconv"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_collection_get := blueprint.Specification {
	id          = .Get,
	name        = "get",
	description = "Reads the value at a path inside an object or array.",
	input       = {
		{name = "value", description = "The value to read into.", shape = .Component, produces = {kind = .Any}},
		{name = "path", description = "A dot-notation string, or an array of string and number segments.", shape = .Component, produces = {kind = .Any}},
		{name = "fallback", description = "Resolved when the path misses.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_collection_get,
	compile     = compile_collection_get,
}

validate_collection_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_collection_get)
	return {type = {kind = .Any}}
}

compile_collection_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	segments := blueprint.emit_field(builder, object, "path")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_collection_get.id, a = value, b = segments, c = fallback})
}

typecheck_collection_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	path_kind := types[node.b].kind
	if path_kind != .String && path_kind != .Array && path_kind != .Any {
		return .Type_Error
	}
	if node.c != machine.NIL_INDEX && node.c >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, node.a) or_return
	path_value := machine.resolve(running_machine, node.b) or_return

	segments: []machine.Value
	switch source in path_value {
	case string:
		parts := strings.split(source, ".", context.temp_allocator)
		listed := make([]machine.Value, len(parts), context.temp_allocator)
		for part, position in parts {
			listed[position] = part
		}
		segments = listed
	case []machine.Value:
		segments = source
	case bool, f64, map[string]machine.Value:
		return nil, .Type_Mismatch
	case:
		return nil, .Type_Mismatch
	}

	current := subject
	for segment in segments {
		stepped, found := step_into(current, segment)
		if !found {
			if node.c == machine.NIL_INDEX {
				return nil, .None
			}
			return machine.resolve(running_machine, node.c)
		}
		current = stepped
	}
	return current, .None
}

@(private)
step_into :: proc(current: machine.Value, segment: machine.Value) -> (stepped: machine.Value, found: bool) {
	switch place in current {
	case map[string]machine.Value:
		name, segment_is_text := segment.(string)
		if !segment_is_text {
			return nil, false
		}
		value, present := place[name]
		return value, present
	case []machine.Value:
		position, resolved := element_position(segment, len(place))
		if !resolved {
			return nil, false
		}
		return place[position], true
	case bool, f64, string:
		return nil, false
	}
	return nil, false
}

@(private)
element_position :: proc(segment: machine.Value, count: int) -> (position: int, resolved: bool) {
	switch index in segment {
	case f64:
		position = int(index)
	case string:
		parsed, parse_ok := strconv.parse_int(index)
		if !parse_ok {
			return 0, false
		}
		position = parsed
	case bool, []machine.Value, map[string]machine.Value:
		return 0, false
	case:
		return 0, false
	}
	return position, position >= 0 && position < count
}

verify_collection_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Register in `components/catalog.odin`:

```odin
	.Get = {collection.typecheck_collection_get, collection.resolve_collection_get, collection.verify_collection_get, true},
```

and append `collection.specification_collection_get` to `specification_catalog`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: get component with dot-notation path access"
```

---

### Task 7: `replace`

**Files:**
- Create: `components/text/replace.odin` (new domain directory `components/text/`, `package text`)
- Modify: `components/catalog.odin` (import `text`, both tables)
- Test: `compiler/text_test.odin` (create)

**Interfaces:**
- Consumes: Task 3 `.Replace` Kind.
- Produces: blueprint component `replace(text, match, replacement, all?)` → `.String`. `all` is a `Boolean_Literal`, optional, default `false` (first occurrence only, matching JavaScript `String.replace`). Node: a = text, b = match, c = replacement, `value` = 1 when `all`.

- [ ] **Step 1: Write the failing tests**

Create `compiler/text_test.odin` (same `@(private = "file")` `run_source` helper body as Task 6):

```odin
package compiler

// replace: first-occurrence by default, every occurrence with all = true.

import "core:testing"

import "../machine"

@(private = "file")
run_source :: proc(test: ^testing.T, source: string) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "blueprint must compile")
	if !ok {
		for problem in report.problems {
			testing.logf(test, "%s: %s", problem.path, problem.message)
		}
		return nil, .Invalid_Node
	}
	defer machine.destroy(&program)
	return machine.run(&program, machine.Host{})
}

@(test)
replace_first_occurrence_by_default :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "a-a-a"},
		"match": {"type": "string", "value": "a"},
		"replacement": {"type": "string", "value": "b"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-a-a")
}

@(test)
replace_every_occurrence_with_all :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "a-a-a"},
		"match": {"type": "string", "value": "a"},
		"replacement": {"type": "string", "value": "b"},
		"all": true}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "b-b-b")
}

@(test)
replace_builds_urls :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "replace",
		"text": {"type": "string", "value": "https://api.github.com/users/{user}/events"},
		"match": {"type": "string", "value": "{user}"},
		"replacement": {"type": "string", "value": "cklmercer"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "https://api.github.com/users/cklmercer/events")
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `replace` unknown.

- [ ] **Step 3: Implement**

Create `components/text/replace.odin`:

```odin
package text

// replace — text, match, replacement: string components; all: boolean
// literal, default false — outputs text with the first occurrence of match
// replaced (or every occurrence when all is true), matching JavaScript's
// String.replace default. node.a = text, node.b = match, node.c =
// replacement; node.value = 1 when all.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_text_replace := blueprint.Specification {
	id          = .Replace,
	name        = "replace",
	description = "Replaces the first (or every) occurrence of a match inside a text.",
	input       = {
		{name = "text", description = "The text to search.", shape = .Component, produces = {kind = .String}},
		{name = "match", description = "The text to find.", shape = .Component, produces = {kind = .String}},
		{name = "replacement", description = "The text to substitute.", shape = .Component, produces = {kind = .String}},
		{name = "all", description = "Replace every occurrence instead of the first.", shape = .Boolean_Literal, requirement = .Optional},
	},
	output      = {kind = .String},
	validate    = validate_text_replace,
	compile     = compile_text_replace,
}

validate_text_replace :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_text_replace)
	return {type = {kind = .String}}
}

compile_text_replace :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	text_index := blueprint.emit_field(builder, object, "text")
	match := blueprint.emit_field(builder, object, "match")
	replacement := blueprint.emit_field(builder, object, "replacement")
	return blueprint.push(
		builder,
		{
			kind = specification_text_replace.id,
			a = text_index,
			b = match,
			c = replacement,
			value = blueprint.boolean_of(object, "all") ? 1 : 0,
		},
	)
}

typecheck_text_replace :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	for operand in ([3]u32{node.a, node.b, node.c}) {
		if types[operand].kind != .String && types[operand].kind != .Any {
			return .Type_Error
		}
	}
	if node.value != 0 && node.value != 1 {
		return .Invalid_Boolean
	}
	types[index] = {kind = .String}
	return .None
}

resolve_text_replace :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve_string_operand(running_machine, node.a) or_return
	match := machine.resolve_string_operand(running_machine, node.b) or_return
	replacement := machine.resolve_string_operand(running_machine, node.c) or_return
	occurrences := node.value == 1 ? -1 : 1
	replaced, _ := strings.replace(subject, match, replacement, occurrences, context.temp_allocator)
	return replaced, .None
}

verify_text_replace :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
```

Register in `components/catalog.odin` (import `"text"`; the entry is pure):

```odin
	.Replace = {text.typecheck_text_replace, text.resolve_text_replace, text.verify_text_replace, true},
```

plus `text.specification_text_replace` in `specification_catalog`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: replace component (first or all occurrences)"
```

---

### Task 8: `reduce` and the callback frame stack in action

**Files:**
- Create: `components/collection/reduce.odin`
- Modify: `components/catalog.odin`
- Test: `compiler/collection_test.odin` (append)

**Interfaces:**
- Consumes: Task 4 `machine.Callback_Frame`, `Machine.frames`, `lookup_callback` (already wired into `context_get`).
- Produces: blueprint component `reduce(list, initial, callback)` → `.Any`. The callback reads `$callback.accumulator`, `$callback.element`, `$callback.index` via `context_get`, and outer loops via `$callback.parent....`. Node: a = list, b = initial, c = callback.

- [ ] **Step 1: Write the failing tests**

Append to `compiler/collection_test.odin`:

```odin
@(test)
reduce_sums_a_list :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "number", "value": 1},
			{"type": "number", "value": 2},
			{"type": "number", "value": 3}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.element"}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 6)
}

@(test)
reduce_nested_callbacks_reach_parents_without_polluting :: proc(test: ^testing.T) {
	// Outer elements 10 and 20; inner elements 1 and 2. Every inner step adds
	// parent.element + element, so: (10+1) + (10+2) + (20+1) + (20+2) = 66.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "number", "value": 10},
			{"type": "number", "value": 20}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "reduce",
			"list": {"type": "array", "items": [
				{"type": "number", "value": 1},
				{"type": "number", "value": 2}]},
			"initial": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"callback": {"type": "sum",
				"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
				"right": {"type": "sum",
					"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.parent.element"}},
					"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.element"}}}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 66)
}

@(test)
reduce_exposes_index :: proc(test: ^testing.T) {
	// Sum of indices over three elements: 0 + 1 + 2 = 3.
	value, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "array", "items": [
			{"type": "string", "value": "a"},
			{"type": "string", "value": "b"},
			{"type": "string", "value": "c"}]},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "sum",
			"left": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}},
			"right": {"type": "context_get", "key": {"type": "string", "value": "$callback.index"}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(f64), 3)
}

@(test)
reduce_rejects_a_non_array_list :: proc(test: ^testing.T) {
	_, run_error := run_source(test, `{
		"type": "reduce",
		"list": {"type": "context_get", "key": {"type": "string", "value": "absent"}},
		"initial": {"type": "number", "value": 0},
		"callback": {"type": "context_get", "key": {"type": "string", "value": "$callback.accumulator"}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.Type_Mismatch)
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `reduce` unknown.

- [ ] **Step 3: Implement**

Create `components/collection/reduce.odin`:

```odin
package collection

// reduce — list: array component, initial: any component, callback:
// component — folds the list into one value. For each element the machine
// pushes a callback frame (accumulator, element, index) and resolves the
// callback, whose output becomes the next accumulator; the callback reads
// its frame through context_get ("$callback.accumulator", ".element",
// ".index", and "$callback.parent..." for enclosing loops). The frame pops
// in a defer, so nested reduces stack cleanly and no error path leaks.
// node.a = list, node.b = initial, node.c = callback.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_collection_reduce := blueprint.Specification {
	id          = .Reduce,
	name        = "reduce",
	description = "Folds a list into one value by resolving a callback per element.",
	input       = {
		{name = "list", description = "The list to fold.", shape = .Component, produces = {kind = .Array}},
		{name = "initial", description = "The starting accumulator.", shape = .Component, produces = {kind = .Any}},
		{name = "callback", description = "Resolved once per element; its output becomes the accumulator.", shape = .Component, produces = {kind = .Any}},
	},
	output      = {kind = .Any},
	validate    = validate_collection_reduce,
	compile     = compile_collection_reduce,
}

validate_collection_reduce :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_collection_reduce)
	return {type = {kind = .Any}}
}

compile_collection_reduce :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	list := blueprint.emit_field(builder, object, "list")
	initial := blueprint.emit_field(builder, object, "initial")
	callback := blueprint.emit_field(builder, object, "callback")
	return blueprint.push(builder, {kind = specification_collection_reduce.id, a = list, b = initial, c = callback})
}

typecheck_collection_reduce :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.a].kind != .Array && types[node.a].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_collection_reduce :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	list_value := machine.resolve(running_machine, node.a) or_return
	elements, list_is_array := list_value.([]machine.Value)
	if !list_is_array {
		return nil, .Type_Mismatch
	}
	accumulator := machine.resolve(running_machine, node.b) or_return
	for element, position in elements {
		append(&running_machine.frames, machine.Callback_Frame{accumulator = accumulator, element = element, index = f64(position)})
		folded, callback_error := machine.resolve(running_machine, node.c)
		pop(&running_machine.frames)
		if callback_error != .None {
			return nil, callback_error
		}
		accumulator = folded
	}
	return accumulator, .None
}

verify_collection_reduce :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Register in `components/catalog.odin` (impure for now — the collapse pass may not fold it):

```odin
	.Reduce = {collection.typecheck_collection_reduce, collection.resolve_collection_reduce, collection.verify_collection_reduce, false},
```

plus `collection.specification_collection_reduce` in `specification_catalog`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass — including the nested-callback test proving frames don't pollute each other.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: reduce with $callback frame stack"
```

---

### Task 9: Codec domain — `json_parse` and `json_print`

**Files:**
- Create: `components/codec/json_parse.odin`, `components/codec/json_print.odin` (new domain, `package codec`)
- Modify: `components/catalog.odin`
- Test: `compiler/codec_test.odin` (create)

**Interfaces:**
- Consumes: Task 3 Kinds/`.Parse_Failed`.
- Produces:
  - `json_parse(text, fallback?)` → `.Any` — unparseable text resolves fallback, else `.Parse_Failed`. Node: a = text, b = fallback | NIL_INDEX.
  - `json_print(value)` → `.String` — deterministic output: object keys sorted, non-finite numbers print `null`. Node: a = value.
  - `codec.json_to_value(document: json.Value) -> machine.Value` (`@(private)` helper both this task and tests exercise through the component).

- [ ] **Step 1: Write the failing tests**

Create `compiler/codec_test.odin` (same `@(private = "file")` `run_source` helper body as Task 6):

```odin
package compiler

// json_parse / json_print round trips and failure paths.

import "core:testing"

import "../machine"

@(private = "file")
run_source :: proc(test: ^testing.T, source: string) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "blueprint must compile")
	if !ok {
		for problem in report.problems {
			testing.logf(test, "%s: %s", problem.path, problem.message)
		}
		return nil, .Invalid_Node
	}
	defer machine.destroy(&program)
	return machine.run(&program, machine.Host{})
}

@(test)
json_parse_reads_structured_text :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "get",
		"value": {"type": "json_parse",
			"text": {"type": "string", "value": "{\"items\": [{\"kind\": \"PushEvent\"}]}"}},
		"path": {"type": "string", "value": "items.0.kind"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "PushEvent")
}

@(test)
json_parse_failure_resolves_fallback_then_errors :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "json_parse",
		"text": {"type": "string", "value": "not json at all {"},
		"fallback": {"type": "string", "value": "safe"}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "safe")

	_, bare_error := run_source(test, `{
		"type": "json_parse",
		"text": {"type": "string", "value": "not json at all {"}}`)
	testing.expect_value(test, bare_error, machine.Run_Error.Parse_Failed)
}

@(test)
json_print_is_deterministic :: proc(test: ^testing.T) {
	value, run_error := run_source(test, `{
		"type": "json_print",
		"value": {"type": "object", "entries": {
			"zebra": {"type": "number", "value": 1},
			"apple": {"type": "string", "value": "a\"b"},
			"flag": {"type": "boolean", "value": true},
			"nothing": {"type": "null"},
			"items": {"type": "array", "items": [{"type": "number", "value": 2}]}}}}`)
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), `{"apple":"a\"b","flag":true,"items":[2],"nothing":null,"zebra":1}`)
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `json_parse` unknown.

- [ ] **Step 3: Implement**

Create `components/codec/json_parse.odin`:

```odin
package codec

// json_parse — text: string component, fallback?: any component — parses
// JSON text into a value. Parsing is a codec, not an HTTP feature: webhook
// payloads, files, and response bodies all pass through here. Unparseable
// text resolves the fallback, or fails the run without one. node.a = text,
// node.b = fallback.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_codec_json_parse := blueprint.Specification {
	id          = .Json_Parse,
	name        = "json_parse",
	description = "Parses JSON text into a value.",
	input       = {
		{name = "text", description = "The JSON text to parse.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the text is not valid JSON.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_codec_json_parse,
	compile     = compile_codec_json_parse,
}

validate_codec_json_parse :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_codec_json_parse)
	return {type = {kind = .Any}}
}

compile_codec_json_parse :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	text := blueprint.emit_field(builder, object, "text")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_codec_json_parse.id, a = text, b = fallback})
}

typecheck_codec_json_parse :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_string_key_with_optional(program, node, index, types) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_codec_json_parse :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	text := machine.resolve_string_operand(running_machine, node.a) or_return
	document, parse_error := json.parse_string(text, json.DEFAULT_SPECIFICATION, false, context.temp_allocator)
	if parse_error != .None {
		if node.b == machine.NIL_INDEX {
			return nil, .Parse_Failed
		}
		return machine.resolve(running_machine, node.b)
	}
	return json_to_value(document), .None
}

// Converts a parsed json.Value tree into a machine Value, temp-allocated
// like every other resolution result.
@(private)
json_to_value :: proc(document: json.Value) -> machine.Value {
	#partial switch content in document {
	case json.Boolean:
		return bool(content)
	case json.Integer:
		return f64(content)
	case json.Float:
		return f64(content)
	case json.String:
		return string(content)
	case json.Array:
		elements := make([]machine.Value, len(content), context.temp_allocator)
		for element, position in content {
			elements[position] = json_to_value(element)
		}
		return elements
	case json.Object:
		entries := make(map[string]machine.Value, allocator = context.temp_allocator)
		for name, element in content {
			entries[name] = json_to_value(element)
		}
		return entries
	}
	return nil
}

verify_codec_json_parse :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Create `components/codec/json_print.odin`:

```odin
package codec

// json_print — value: any component — writes a value as JSON text.
// Deterministic: object keys are sorted, and non-finite numbers (which
// JSON cannot express) print as null. node.a = value.

import "core:encoding/json"
import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_codec_json_print := blueprint.Specification {
	id          = .Json_Print,
	name        = "json_print",
	description = "Writes a value as JSON text.",
	input       = {{name = "value", description = "The value to write.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .String},
	validate    = validate_codec_json_print,
	compile     = compile_codec_json_print,
}

validate_codec_json_print :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_codec_json_print)
	return {type = {kind = .String}}
}

compile_codec_json_print :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_codec_json_print.id, a = value})
}

typecheck_codec_json_print :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .String}
	return .None
}

resolve_codec_json_print :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	value := machine.resolve(running_machine, node.a) or_return
	builder := strings.builder_make(context.temp_allocator)
	write_json(&builder, value)
	return strings.to_string(builder), .None
}

@(private)
write_json :: proc(builder: ^strings.Builder, value: machine.Value) {
	switch content in value {
	case bool:
		strings.write_string(builder, content ? "true" : "false")
	case f64:
		if math.is_nan(content) || math.is_inf(content) {
			strings.write_string(builder, "null")
			return
		}
		buffer: [32]u8
		printed := strconv.append_float(buffer[:], content, 'g', -1, 64)
		if len(printed) > 0 && printed[0] == '+' {
			printed = printed[1:]
		}
		strings.write_string(builder, printed)
	case string:
		write_json_text(builder, content)
	case []machine.Value:
		strings.write_byte(builder, '[')
		for element, position in content {
			if position > 0 {
				strings.write_byte(builder, ',')
			}
			write_json(builder, element)
		}
		strings.write_byte(builder, ']')
	case map[string]machine.Value:
		names := make([dynamic]string, 0, len(content), context.temp_allocator)
		for name in content {
			append(&names, name)
		}
		slice.sort(names[:])
		strings.write_byte(builder, '{')
		for name, position in names {
			if position > 0 {
				strings.write_byte(builder, ',')
			}
			write_json_text(builder, name)
			strings.write_byte(builder, ':')
			write_json(builder, content[name])
		}
		strings.write_byte(builder, '}')
	case:
		strings.write_string(builder, "null")
	}
}

@(private)
write_json_text :: proc(builder: ^strings.Builder, text: string) {
	strings.write_byte(builder, '"')
	for character in transmute([]u8)text {
		switch character {
		case '"':
			strings.write_string(builder, "\\\"")
		case '\\':
			strings.write_string(builder, "\\\\")
		case '\n':
			strings.write_string(builder, "\\n")
		case '\r':
			strings.write_string(builder, "\\r")
		case '\t':
			strings.write_string(builder, "\\t")
		case:
			if character < 0x20 {
				buffer: [8]u8
				strings.write_string(builder, "\\u00")
				strings.write_string(builder, strconv.append_int(buffer[:], i64(character), 16))
			} else {
				strings.write_byte(builder, character)
			}
		}
	}
	strings.write_byte(builder, '"')
}

verify_codec_json_print :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .String)
}
```

(If `strconv.append_float`'s signature differs in the local Odin version, check `core:strconv` and adapt — the requirement is shortest round-trip decimal without a leading `+`. The determinism test pins the exact expected text.)

Register in `components/catalog.odin` (import `"codec"`; both are pure):

```odin
	.Json_Parse = {codec.typecheck_codec_json_parse, codec.resolve_codec_json_parse, codec.verify_codec_json_parse, true},
	.Json_Print = {codec.typecheck_codec_json_print, codec.resolve_codec_json_print, codec.verify_codec_json_print, true},
```

plus both specifications in `specification_catalog`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: codec domain with json_parse and json_print"
```

---

### Task 10: HTTP primitives — `Host.request`, `request_send`, `header_get`, `header_set`

**Files:**
- Modify: `machine/host.odin`
- Create: `components/http/request_send.odin`, `components/http/header_get.odin`, `components/http/header_set.odin` (new domain, `package http`)
- Modify: `components/catalog.odin`
- Test: `compiler/http_test.odin` (create)

**Interfaces:**
- Consumes: canonical message shapes from the spec — Request `{method, url, headers, body}`, Response `{status, headers, body}` — as plain object Values.
- Produces:
  - `Host` gains: `request: proc(user: rawptr, method: string, url: string, headers: map[string]string, body: string) -> (status: int, response_headers: map[string]string, response_body: string, ok: bool)` — transport only, results in `context.temp_allocator`. `default_host` leaves it nil.
  - `request_send(request)` → `.Any` Response value. Transport failure or nil proc → `.Effect_Failed`. Non-2xx status is data, not an error. The response body stays a RAW string.
  - `header_get(message, name, fallback?)` → `.Any` — case-insensitive name matching.
  - `header_set(message, name, value)` → `.Any` — functional update, name normalized to lowercase.

- [ ] **Step 1: Write the failing tests**

Create `compiler/http_test.odin`:

```odin
package compiler

// The HTTP primitives against a recording mock host.

import "core:strings"
import "core:testing"

import "../machine"

Recorded_Request :: struct {
	method: string,
	url:    string,
	accept: string,
	body:   string,
}

@(private = "file")
recording: Recorded_Request

@(private = "file")
mock_host :: proc() -> machine.Host {
	host := machine.Host {
		request = proc(user: rawptr, method: string, url: string, headers: map[string]string, body: string) -> (status: int, response_headers: map[string]string, response_body: string, ok: bool) {
			recorded := (^Recorded_Request)(user)
			recorded.method = strings.clone(method, context.temp_allocator)
			recorded.url = strings.clone(url, context.temp_allocator)
			for name, value in headers {
				if name == "accept" {
					recorded.accept = strings.clone(value, context.temp_allocator)
				}
			}
			recorded.body = strings.clone(body, context.temp_allocator)

			response_headers = make(map[string]string, allocator = context.temp_allocator)
			response_headers["Content-Type"] = "application/json"
			return 200, response_headers, `[{"type": "PushEvent"}]`, true
		},
	}
	host.user = &recording
	return host
}

@(private = "file")
run_source_with_host :: proc(test: ^testing.T, source: string, host: machine.Host) -> (value: machine.Value, run_error: machine.Run_Error) {
	program, report, ok := compile(transmute([]byte)source)
	defer destroy_report(&report)
	testing.expect(test, ok, "blueprint must compile")
	if !ok {
		for problem in report.problems {
			testing.logf(test, "%s: %s", problem.path, problem.message)
		}
		return nil, .Invalid_Node
	}
	defer machine.destroy(&program)
	return machine.run(&program, host)
}

REQUEST_OBJECT :: `{"type": "object", "entries": {
	"method": {"type": "string", "value": "GET"},
	"url": {"type": "string", "value": "https://example.test/events"},
	"headers": {"type": "object", "entries": {"accept": {"type": "string", "value": "application/json"}}},
	"body": {"type": "null"}}}`

@(test)
request_send_calls_the_host_and_shapes_the_response :: proc(test: ^testing.T) {
	recording = {}
	value, run_error := run_source_with_host(test, `{"type": "request_send", "request": ` + REQUEST_OBJECT + `}`, mock_host())
	testing.expect_value(test, run_error, machine.Run_Error.None)

	response := value.(map[string]machine.Value)
	testing.expect_value(test, response["status"].(f64), 200)
	testing.expect_value(test, response["body"].(string), `[{"type": "PushEvent"}]`)
	testing.expect_value(test, recording.method, "GET")
	testing.expect_value(test, recording.url, "https://example.test/events")
	testing.expect_value(test, recording.accept, "application/json")
}

@(test)
request_send_without_a_capable_host_fails_cleanly :: proc(test: ^testing.T) {
	_, run_error := run_source_with_host(test, `{"type": "request_send", "request": ` + REQUEST_OBJECT + `}`, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.Effect_Failed)
}

@(test)
header_get_matches_case_insensitively :: proc(test: ^testing.T) {
	recording = {}
	value, run_error := run_source_with_host(test, `{
		"type": "header_get",
		"message": {"type": "request_send", "request": ` + REQUEST_OBJECT + `},
		"name": {"type": "string", "value": "content-type"}}`, mock_host())
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "application/json")
}

@(test)
header_set_normalizes_and_replaces :: proc(test: ^testing.T) {
	value, run_error := run_source_with_host(test, `{
		"type": "header_get",
		"message": {"type": "header_set",
			"message": ` + REQUEST_OBJECT + `,
			"name": {"type": "string", "value": "Accept"},
			"value": {"type": "string", "value": "text/html"}},
		"name": {"type": "string", "value": "ACCEPT"}}`, machine.Host{})
	testing.expect_value(test, run_error, machine.Run_Error.None)
	testing.expect_value(test, value.(string), "text/html")
}
```

- [ ] **Step 2: Run to verify failure**

Run: `odin test compiler`
Expected: FAIL — `Host` has no `request` field.

- [ ] **Step 3: Implement**

`machine/host.odin` — add to `Host` (after `random`):

```odin
	// Transport only: perform the HTTP exchange and answer with the raw
	// response. The machine builds the request value, checks it, and shapes
	// the response; parsing bodies is the author's job (json_parse). Results
	// are allocated in context.temp_allocator. default_host leaves this nil —
	// Odin core has no TLS — so programs that reach the network require a
	// capable host (the CLI supplies one backed by curl).
	request: proc(user: rawptr, method: string, url: string, headers: map[string]string, body: string) -> (status: int, response_headers: map[string]string, response_body: string, ok: bool),
```

Create `components/http/request_send.odin`:

```odin
package http

// request_send — request: a Request-shaped object component — performs the
// exchange through the host and outputs a Response-shaped object:
// {"status": number, "headers": object, "body": string}. Transport failure
// is a run error; a non-2xx status is data the author guards. The body
// stays a raw string — json_parse is explicit. node.a = request.

import "core:encoding/json"

import "../../blueprint"
import "../../machine"

specification_http_request_send := blueprint.Specification {
	id          = .Request_Send,
	name        = "request_send",
	description = "Sends an HTTP request value through the host and outputs the response value.",
	input       = {{name = "request", description = "The request object: method, url, headers, body.", shape = .Component, produces = {kind = .Any}}},
	output      = {kind = .Any},
	validate    = validate_http_request_send,
	compile     = compile_http_request_send,
}

validate_http_request_send :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_request_send)
	return {type = {kind = .Any}}
}

compile_http_request_send :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	request := blueprint.emit_field(builder, object, "request")
	return blueprint.push(builder, {kind = specification_http_request_send.id, a = request})
}

typecheck_http_request_send :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	machine.typecheck_any_operand(node, index) or_return
	types[index] = {kind = .Any}
	return .None
}

resolve_http_request_send :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, node.a) or_return
	message, message_is_object := subject.(map[string]machine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}

	method, method_is_text := message["method"].(string)
	url, url_is_text := message["url"].(string)
	if !method_is_text || !url_is_text {
		return nil, .Type_Mismatch
	}

	headers := make(map[string]string, allocator = context.temp_allocator)
	if headers_value, headers_present := message["headers"]; headers_present && headers_value != nil {
		header_entries, headers_are_object := headers_value.(map[string]machine.Value)
		if !headers_are_object {
			return nil, .Type_Mismatch
		}
		for name, header_value in header_entries {
			text, header_is_text := header_value.(string)
			if !header_is_text {
				return nil, .Type_Mismatch
			}
			headers[name] = text
		}
	}

	body := ""
	if body_value, body_present := message["body"]; body_present && body_value != nil {
		text, body_is_text := body_value.(string)
		if !body_is_text {
			return nil, .Type_Mismatch
		}
		body = text
	}

	host := running_machine.host
	if host.request == nil {
		return nil, .Effect_Failed
	}
	status, response_headers, response_body, answered := host.request(host.user, method, url, headers, body)
	if !answered {
		return nil, .Effect_Failed
	}

	header_values := make(map[string]machine.Value, allocator = context.temp_allocator)
	for name, header_value in response_headers {
		header_values[name] = header_value
	}
	response := make(map[string]machine.Value, allocator = context.temp_allocator)
	response["status"] = f64(status)
	response["headers"] = header_values
	response["body"] = response_body
	return response, .None
}

verify_http_request_send :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	response, response_is_object := result.(map[string]machine.Value)
	if !response_is_object {
		return .Invalid_Output
	}
	if _, status_is_number := response["status"].(f64); !status_is_number {
		return .Invalid_Output
	}
	return .None
}
```

Create `components/http/header_get.odin`:

```odin
package http

// header_get — message: a Request- or Response-shaped object component,
// name: string component, fallback?: any component — reads a header,
// matching names case-insensitively (the reason this is not plain get).
// A missing header resolves the fallback, or null. node.a = message,
// node.b = name, node.c = fallback.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_http_header_get := blueprint.Specification {
	id          = .Header_Get,
	name        = "header_get",
	description = "Reads a header from a request or response, case-insensitively.",
	input       = {
		{name = "message", description = "The request or response object.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name.", shape = .Component, produces = {kind = .String}},
		{name = "fallback", description = "Resolved when the header is missing.", shape = .Component, produces = {kind = .Any}, requirement = .Optional},
	},
	output      = {kind = .Any},
	validate    = validate_http_header_get,
	compile     = compile_http_header_get,
}

validate_http_header_get :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_header_get)
	return {type = {kind = .Any}}
}

compile_http_header_get :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	message := blueprint.emit_field(builder, object, "message")
	name := blueprint.emit_field(builder, object, "name")
	fallback := blueprint.emit_optional_field(builder, object, "fallback")
	return blueprint.push(builder, {kind = specification_http_header_get.id, a = message, b = name, c = fallback})
}

typecheck_http_header_get :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .String && types[node.b].kind != .Any {
		return .Type_Error
	}
	if node.c != machine.NIL_INDEX && node.c >= index {
		return .Invalid_Child
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_get :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	message := resolve_message_headers(running_machine, node.a) or_return
	wanted := machine.resolve_string_operand(running_machine, node.b) or_return
	for name, header_value in message {
		if strings.equal_fold(name, wanted) {
			return header_value, .None
		}
	}
	if node.c == machine.NIL_INDEX {
		return nil, .None
	}
	return machine.resolve(running_machine, node.c)
}

// Resolves a message node and returns its "headers" object; a message that
// is not an object, or whose headers are not an object, is a run error —
// unlike get, the message shape is this domain's contract.
@(private)
resolve_message_headers :: proc(running_machine: ^machine.Machine, index: u32) -> (headers: map[string]machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, index) or_return
	message, message_is_object := subject.(map[string]machine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}
	headers_value, headers_present := message["headers"]
	if !headers_present || headers_value == nil {
		return nil, .Type_Mismatch
	}
	entries, headers_are_object := headers_value.(map[string]machine.Value)
	if !headers_are_object {
		return nil, .Type_Mismatch
	}
	return entries, .None
}

verify_http_header_get :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Any)
}
```

Create `components/http/header_set.odin`:

```odin
package http

// header_set — message, name, value components — outputs a new message
// value with the header set: a functional update that works on requests
// and responses alike. Names normalize to lowercase, and any existing
// header whose name matches case-insensitively is replaced. node.a =
// message, node.b = name, node.c = value.

import "core:encoding/json"
import "core:strings"

import "../../blueprint"
import "../../machine"

specification_http_header_set := blueprint.Specification {
	id          = .Header_Set,
	name        = "header_set",
	description = "Outputs a copy of a request or response with a header set.",
	input       = {
		{name = "message", description = "The request or response object.", shape = .Component, produces = {kind = .Any}},
		{name = "name", description = "The header name; stored lowercase.", shape = .Component, produces = {kind = .String}},
		{name = "value", description = "The header value.", shape = .Component, produces = {kind = .String}},
	},
	output      = {kind = .Any},
	validate    = validate_http_header_set,
	compile     = compile_http_header_set,
}

validate_http_header_set :: proc(report: ^blueprint.Report, object: json.Object, path: string) -> blueprint.Produced {
	blueprint.validate_fields(report, object, path, specification_http_header_set)
	return {type = {kind = .Any}}
}

compile_http_header_set :: proc(builder: ^blueprint.Builder, object: json.Object) -> u32 {
	message := blueprint.emit_field(builder, object, "message")
	name := blueprint.emit_field(builder, object, "name")
	value := blueprint.emit_field(builder, object, "value")
	return blueprint.push(builder, {kind = specification_http_header_set.id, a = message, b = name, c = value})
}

typecheck_http_header_set :: proc(program: machine.Program, node: machine.Node, index: u32, types: []machine.Type) -> machine.Load_Error {
	if node.a >= index || node.b >= index || node.c >= index {
		return .Invalid_Child
	}
	if types[node.b].kind != .String && types[node.b].kind != .Any {
		return .Type_Error
	}
	if types[node.c].kind != .String && types[node.c].kind != .Any {
		return .Type_Error
	}
	types[index] = {kind = .Any}
	return .None
}

resolve_http_header_set :: proc(running_machine: ^machine.Machine, node: machine.Node) -> (result: machine.Value, error: machine.Run_Error) {
	subject := machine.resolve(running_machine, node.a) or_return
	message, message_is_object := subject.(map[string]machine.Value)
	if !message_is_object {
		return nil, .Type_Mismatch
	}
	name := machine.resolve_string_operand(running_machine, node.b) or_return
	value := machine.resolve_string_operand(running_machine, node.c) or_return

	updated := make(map[string]machine.Value, allocator = context.temp_allocator)
	for property, property_value in message {
		updated[property] = property_value
	}
	headers := make(map[string]machine.Value, allocator = context.temp_allocator)
	if headers_value, headers_present := message["headers"]; headers_present && headers_value != nil {
		existing, headers_are_object := headers_value.(map[string]machine.Value)
		if !headers_are_object {
			return nil, .Type_Mismatch
		}
		for header_name, header_value in existing {
			if strings.equal_fold(header_name, name) {
				continue
			}
			headers[header_name] = header_value
		}
	}
	headers[strings.to_lower(name, context.temp_allocator)] = value
	updated["headers"] = headers
	return updated, .None
}

verify_http_header_set :: proc(running_machine: ^machine.Machine, node: machine.Node, result: machine.Value) -> machine.Run_Error {
	return machine.verify_output(result, .Object)
}
```

Register in `components/catalog.odin` (import `"http"`):

```odin
	.Request_Send = {http.typecheck_http_request_send, http.resolve_http_request_send, http.verify_http_request_send, false},
	.Header_Get   = {http.typecheck_http_header_get, http.resolve_http_header_get, http.verify_http_header_get, true},
	.Header_Set   = {http.typecheck_http_header_set, http.resolve_http_header_set, http.verify_http_header_set, true},
```

plus the three specifications in `specification_catalog`.

- [ ] **Step 4: Run the full suite**

Run: `odin test tests && odin test compiler`
Expected: ALL pass.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: http primitives request_send, header_get, header_set; Host.request"
```
