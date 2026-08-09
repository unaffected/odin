# Ruthless Engine (Odin)

A workflow/expression engine. Workflows are authored as JSON, compiled once
into a compact binary, and the binary is what the app consumes — in a game
loop or an API worker.

## Vocabulary

| Term | Meaning |
|------|---------|
| **Schema** | A task's declarative half, shaped like an MCP tool: id, name, description, input, output. Also the authored JSON document those schemas validate. |
| **Task** | One node in an authored document (`number.sum`, `effect.log`, `flow.conditional`, ...). |
| **Report** | Every problem a document has, collected in one pass, each with its JSON path. |
| **Program** | The compiled binary artifact (`.rp`): flat node table + string table. |
| **Engine** | Runs a program and produces a **Value** (null, toggle, number, text, list, or dictionary). |
| **Host** | The procs an app supplies for impure tasks (log today; http/db later). |

## Lifecycle

Every task implements the same five stages, and each stage is one proc.
Validation guards a task's **inputs**; verification guards its
**outputs** — which matters most where the output can be unexpected, i.e.
every answer a host gives an impure task:

| Stage | Proc | When | Question it answers |
|-------|------|------|---------------------|
| **validate** | `validate_<name>` | author time | Do the inputs match the input schema? |
| **compile** | `compile_<name>` | author time | What nodes does this task emit? |
| **typecheck** | `typecheck_<name>` | load time | Does this binary uphold every invariant? |
| **resolve** | `resolve_<name>` | run time | What value does this task output? |
| **verify** | `verify_<name>` | run time | Does the output match the output schema? |

## Types

Output types are structural and use the platform names: `Null`, `Toggle`,
`Number`, `Text`, `List`, `Dictionary` — plus `Any` for the cases that are
genuinely unknowable statically. A list knows its element type (the join of
what its items output — `[number, sum]` is a list of numbers, never a list
of "anything"); a dictionary knows the name and type of every property.
`Any` appears only where types truly diverge, such as a conditional whose
branches disagree — it is never a shortcut.

## Layout

```
engine/      Runtime: program format, loader/typecheck, resolver, output verification. What a game links.
schema/      Compilation machinery: Schema, Report, messages, validate/emit passes.
tasks/       THE task catalog — one package per module, one file per task, ids dot-namespaced by module:
  value/        value.noop, value.null, value.toggle, value.number, value.text, value.list, value.dictionary,
                value.is_null, value.is_toggle, value.is_number, value.is_text, value.is_list, value.is_dictionary,
                value.is_any, value.length, value.get
  number/       number.sum, number.product, number.quotient, number.remainder,
                number.positive, number.negative, number.integer, number.multiple_of
  text/         text.contains, text.starts_with, text.ends_with, text.matches, text.replace
  list/         list.reduce
  dictionary/   (reserved — no tasks yet)
  guard/        guard.equal, guard.greater, guard.greater_or_equal, guard.less, guard.less_or_equal,
                guard.between, guard.between_or_equal
  logic/        logic.all, logic.some, logic.none
  flow/         flow.sequence, flow.conditional, flow.guard
  context/      context.get, context.set, context.exists, context.type
  request/      request.send, request.header_get, request.header_set,
                request.create, request.get, request.post, request.put, request.patch, request.delete
  codec/        codec.json_parse, codec.json_print
  effect/       effect.log, effect.random
  validate/     (reserved — no tasks yet)
compiler/    `compile` — the public document → program entry point.
cli/         `ruthless compile x.json [-o x.rp]` and `ruthless run x.rp`
tests/       The whole test suite: runtime, format, and pipeline tests in one package.
examples/    Sample documents
```

The architecture is built to scale to hundreds of tasks:

- **One file per task, everything together.** `tasks/number/sum.odin`
  holds `number.sum`'s Schema and its five lifecycle procs. The whole
  task, one file; a new module is a new directory.
- **Module-qualified proc names.** Every lifecycle proc is
  `<stage>_<module>_<name>` (`resolve_guard_equal`,
  `compile_number_sum`, `validate_flow_guard`), and schema
  variables follow (`schema_guard_equal`) — collision-proof and
  grep-exact across hundreds of tasks.
- **Declarative, MCP-shaped schemas.** A task states its id, name,
  description, input schema, and output schema as data. The shared validator
  in `schema/validate.odin` enforces the input schema, so a typical
  `validate_<name>` is one line.
- **One voice for every message.** All error prose lives in
  `schema/messages.odin`; task code never formats a sentence.
- **One registration point.** `tasks/catalog.odin` registers every
  task into the engine's runtime catalog (an exhaustive enumerated
  array — forgetting one is a compile error) and the schema package's
  schema catalog, via an `@(init)` proc that runs at program start.
  Importing `tasks` — the compiler does, so the CLI and tests get it
  transitively — is what registers them; a build that links only the engine
  stays safe, because unregistered kinds fail typecheck.

## Safety model

Checks happen at three layers — inputs at author time, structure at load
time, outputs at run time:

1. **Author time (validate the inputs).** Pass one walks the whole tree
   against each task's input schema — unknown tasks, missing and
   unknown fields, wrong field shapes, and static type checks (`number.sum`
   operands must produce numbers, a `flow.conditional`'s condition must
   produce a toggle, ...). Every problem lands in the Report, not just the
   first, and a task that already failed is poisoned so one mistake reads
   as one problem:

   ```
   error: broken.json: the schema has 2 problems.

     $.steps[0]
       The "message" field of "effect.log" is missing.

     $.steps[1].left
       The "left" field of "number.sum" must produce a number, but "value.text" produces text.
   ```

   Pass two (emit) runs only on a clean report, so it cannot fail.
2. **Load time (typecheck the artifact).** The engine never trusts program
   bytes. `engine.load` checks magic/version, bounds-checks every index, and
   re-establishes every node's output type. Nodes are stored in postorder and
   every child index must be strictly less than its parent's, so cycles and
   infinite resolution are impossible by construction.
3. **Run time (resolve, then verify the outputs).** Resolution returns
   `(Value, Run_Error)` — no panics. After every resolution the engine runs
   the task's `verify` proc, checking the value actually produced
   against the output schema. Division/modulo by zero is an error, and every
   impure task calls through the `Host`, whose answer is checked before
   resolution continues — a host that says it drew random(1, 6) and answers
   999 is a failed effect, not a value.

## Impure tasks

The engine itself does no I/O or nondeterminism. Impure tasks (today:
`effect.log`, `effect.random`) call a proc on `engine.Host` that the
app provides:

```odin
value, error := engine.run(&program, engine.Host{user = &my_state, log = my_log_proc})
```

The engine validates the task's inputs before calling the host and
verifies the host's answer after. Future impure tasks (`request.send`
already does; `db`, ...) each get a proc here — which is also what makes
them mockable: the test suite runs workflows against a recording host and
asserts on the calls, the same way the PHP prototype used Mockery.

## Task catalog

| Module | Type | Input | Output |
|--------|------|-------|--------|
| value | `value.null` | — | null |
| value | `value.toggle` | `value` | toggle |
| value | `value.number` | `value` | number |
| value | `value.text` | `value` | text |
| value | `value.list` | `items` (tasks) | list; element type is the join of the items |
| value | `value.dictionary` | `entries` (name → task) | dictionary; typed per property |
| value | `value.noop` | — | null |
| value | `value.is_null`, `value.is_toggle`, `value.is_number`, `value.is_text`, `value.is_list`, `value.is_dictionary`, `value.is_any` | `value` (any task) | toggle |
| value | `value.length` | `value` (text/list/dictionary task) | number (rune/element/entry count) |
| value | `value.get` | `value`, `path` | the value at that path |
| number | `number.sum`, `number.product`, `number.quotient`, `number.remainder` | `left`, `right` (number tasks) | number |
| number | `number.positive`, `number.negative`, `number.integer` | `value` (number task) | toggle |
| number | `number.multiple_of` | `value`, `divisor` (number tasks; zero divisor is an error) | toggle |
| text | `text.contains`, `text.starts_with`, `text.ends_with` | `value` + `search`/`prefix`/`suffix` (text tasks) | toggle |
| text | `text.matches` | `value` (text task), `pattern` (literal regex, checked at author time) | toggle |
| text | `text.replace` | `value`, `search`, `replacement` (text tasks) | text |
| list | `list.reduce` | `list`, `initial`, `callback` (tasks) | the folded value |
| guard | `guard.equal` | `left`, `right` (any tasks; deep equality) | toggle |
| guard | `guard.greater`, `guard.greater_or_equal`, `guard.less`, `guard.less_or_equal` | `left`, `right` (number tasks) | toggle |
| guard | `guard.between` (strict), `guard.between_or_equal` (inclusive) | `value`, `minimum`, `maximum` (number tasks) | toggle |
| logic | `logic.all`, `logic.some`, `logic.none` | `conditions` (toggle tasks) | toggle |
| flow | `flow.sequence` | `steps` (any tasks) | value of last step |
| flow | `flow.conditional` | `condition` (toggle), `on_pass`, `on_fail?` | branch value |
| flow | `flow.guard` | `condition` (toggle), `message` (literal text) | null on pass; fails the run with the message otherwise |
| context | `context.get`, `context.set`, `context.exists`, `context.type` | `key` (text task), ... | reads/writes the run context |
| request | `request.send` | `request` (a Request-shaped dictionary task) | the response value (impure: host performs it) |
| request | `request.header_get`, `request.header_set` | `message`, `name`, ... | header read/write, case-insensitive |
| request | `request.create`, `request.get`, `request.post`, `request.put`, `request.patch`, `request.delete` | `method`/`url`/`headers?`/`body?` | Request-shaped dictionary (composites) |
| codec | `codec.json_parse`, `codec.json_print` | `value` | parsed/printed text |
| effect | `effect.random` | `min`, `max` (number tasks) | number (impure: host draws it) |
| effect | `effect.log` | `message`, `level?` (`debug`/`info`/`warning`/`error`) | null (impure: host logs it) |

### Validation, the engine's way

Every validation rule is a task. Predicates (the `guard` module) output
toggles and compose through `logic` — `logic.all` is allOf, `logic.some` is
anyOf, `logic.none` is noneOf, exactly the Respect Validation composition
model. Enforcement is `flow.guard`: true passes and outputs null, false
stops the run with `Run_Error.Guard_Failed` and records the message on
`Engine.failed_guard_message` for the host or CLI to report. Size rules are
composed, not enumerated: `value.length` turns text, a list, or a
dictionary into a number, and the number guards do the rest —
`guard.between` over `value.length` instead of a family of
`length_between` tasks:

```json
{"type": "flow.guard",
 "condition": {"type": "guard.between_or_equal",
   "value": {"type": "value.length", "value": {"type": "value.text", "value": "ruthless"}},
   "minimum": {"type": "value.number", "value": 3},
   "maximum": {"type": "value.number", "value": 20}},
 "message": "the username must be 3 to 20 characters"}
```

List items and dictionary entries are tasks all the way down — a plain
JSON document is just the case where every one is a literal, and any item
can be computed:

```json
{"type": "value.list", "items": [
  {"type": "value.number", "value": 1},
  {"type": "number.sum", "left": {"type": "value.number", "value": 2}, "right": {"type": "value.number", "value": 3}}
]}
```

Semantics note vs the PHP prototype: `number.remainder` is a float modulo
(`fmod`), not PHP's integer-truncating `%`.

### Adding a task

The set is closed at compile time (no plugin loading) and adding one is
mechanical — one file and two registration lines:

1. Add its `Kind` in `engine/program.odin`.
2. Create `tasks/<module>/<name>.odin` holding its Schema
   (`schema_<module>_<name>`, JSON-facing id `"<module>.<name>"`) and its
   five lifecycle procs: `validate_<module>_<name>`, `compile_<module>_<name>`,
   `typecheck_<module>_<name>`, `resolve_<module>_<name>`,
   `verify_<module>_<name>`. A new module is a new directory (and one import
   line in the catalog).
3. Register it in both tables in `tasks/catalog.odin`. The runtime
   catalog is an exhaustive enumerated array, so a missing registration is a
   compile error.
4. Impure? Give it a proc on `Host` (`engine/host.odin`) instead of doing
   I/O directly.

A future value type (a date, a vector, an ObjectId, ...) is the same recipe
plus one member in `engine.Type_Kind`.

## Binary format (`.rp`)

Version 5: sectioned pools, zero-copy on load. Little-endian throughout;
the consts section is padded to 8-byte alignment.

```
header (32 B)
  magic "RTHL" | version u16 = 5 | flags u16 | root u32
  node_count u32 | operand_count u32 | const_count u32
  string_count u32 | blob_length u32

nodes     8 B each: kind u8 | flags u8 | count u16 | first u32
operands  u32 pool, tagged in the top 2 bits:
            00 node ref | 01 const ref | 10 string ref | 11 immediate
          payload = low 30 bits
consts    f64[], 8-byte aligned, deduplicated at encode time
strings   (offset u32, length u32)[] table, then UTF-8 blob
```

A node's operands are the contiguous pool slice `[first, first+count)`;
what each position means is the task's contract. Numbers live in the
const pool (small non-negative integers ride as immediates); toggles and
log levels are immediates. Optional inputs are simply absent operands —
`count` tells. `load` verifies the header, runs one O(n) structural pass
(every tag and index in range, node refs strictly below their parent),
typechecks, and then casts `nodes`/`operands`/`consts` straight into the
buffer — the only allocation is the small `strings` slice into the blob.
Corrupt bytes fail closed with nothing leaked; an unaligned buffer is
copied into an aligned allocation (still at most one copy total).

## Develop

```sh
odin test tests                         # full test suite
odin build cli -out:bin/ruthless        # build the CLI
./bin/ruthless compile examples/threshold.json
./bin/ruthless run examples/threshold.rp
```
