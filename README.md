# Ruthless Engine (Odin)

A workflow/expression engine. Workflows are authored as JSON, compiled once
into a compact binary, and the binary is what the app consumes — in a game
loop or an API worker.

## Vocabulary

| Term | Meaning |
|------|---------|
| **Schema** | A component's declarative half, shaped like an MCP tool: id, name, description, input, output. Also the authored JSON document those schemas validate. |
| **Component** | One node in an authored document (`sum`, `log`, `conditional`, ...). |
| **Report** | Every problem a document has, collected in one pass, each with its JSON path. |
| **Program** | The compiled binary artifact (`.rp`): flat node table + string table. |
| **Engine** | Runs a program and produces a **Value** (null, toggle, number, text, list, or dictionary). |
| **Host** | The procs an app supplies for impure components (log today; http/db later). |

## Lifecycle

Every component implements the same five stages, and each stage is one proc.
Validation guards a component's **inputs**; verification guards its
**outputs** — which matters most where the output can be unexpected, i.e.
every answer a host gives an impure component:

| Stage | Proc | When | Question it answers |
|-------|------|------|---------------------|
| **validate** | `validate_<name>` | author time | Do the inputs match the input schema? |
| **compile** | `compile_<name>` | author time | What nodes does this component emit? |
| **typecheck** | `typecheck_<name>` | load time | Does this binary uphold every invariant? |
| **resolve** | `resolve_<name>` | run time | What value does this component output? |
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
components/  THE component catalog — one package per domain, one file per component:
  value/        null, toggle, number, text, list, dictionary, noop
  arithmetic/   sum, product, quotient, remainder
  guard/        toggle predicates: equals, ordering, range, type, number, and text guards
  collection/   length
  logic/        all, some, none
  flow/         sequence, conditional, guard
  effect/       log, random
compiler/    `compile` — the public document → program entry point.
cli/         `ruthless compile x.json [-o x.rp]` and `ruthless run x.rp`
tests/       The whole test suite: runtime, format, and pipeline tests in one package.
examples/    Sample documents
```

The architecture is built to scale to hundreds of components:

- **One file per component, everything together.** `components/arithmetic/sum.odin`
  holds sum's Schema and its five lifecycle procs. The whole component,
  one file; a new domain is a new directory.
- **Domain-qualified proc names.** Every lifecycle proc is
  `<stage>_<domain>_<component>` (`resolve_guard_equals`,
  `compile_arithmetic_sum`, `validate_flow_guard`), and schema
  variables follow (`schema_guard_equals`) — collision-proof and
  grep-exact across hundreds of components.
- **Declarative, MCP-shaped schemas.** A component states its id, name,
  description, input schema, and output schema as data. The shared validator
  in `schema/validate.odin` enforces the input schema, so a typical
  `validate_<name>` is one line.
- **One voice for every message.** All error prose lives in
  `schema/messages.odin`; component code never formats a sentence.
- **One registration point.** `components/catalog.odin` registers every
  component into the engine's runtime catalog (an exhaustive enumerated
  array — forgetting one is a compile error) and the schema package's
  schema catalog, via an `@(init)` proc that runs at program start.
  Importing `components` — the compiler does, so the CLI and tests get it
  transitively — is what registers them; a build that links only the engine
  stays safe, because unregistered kinds fail typecheck.

## Safety model

Checks happen at three layers — inputs at author time, structure at load
time, outputs at run time:

1. **Author time (validate the inputs).** Pass one walks the whole tree
   against each component's input schema — unknown components, missing and
   unknown fields, wrong field shapes, and static type checks (`sum` operands
   must produce numbers, a `conditional`'s condition must produce a
   toggle, ...). Every problem lands in the Report, not just the first, and
   a component that already failed is poisoned so one mistake reads as one
   problem:

   ```
   error: broken.json: the schema has 2 problems.

     $.steps[0]
       The "message" field of "log" is missing.

     $.steps[1].left
       The "left" field of "sum" must produce a number, but "text" produces text.
   ```

   Pass two (emit) runs only on a clean report, so it cannot fail.
2. **Load time (typecheck the artifact).** The engine never trusts program
   bytes. `engine.load` checks magic/version, bounds-checks every index, and
   re-establishes every node's output type. Nodes are stored in postorder and
   every child index must be strictly less than its parent's, so cycles and
   infinite resolution are impossible by construction.
3. **Run time (resolve, then verify the outputs).** Resolution returns
   `(Value, Run_Error)` — no panics. After every resolution the engine runs
   the component's `verify` proc, checking the value actually produced
   against the output schema. Division/modulo by zero is an error, and every
   impure component calls through the `Host`, whose answer is checked before
   resolution continues — a host that says it drew random(1, 6) and answers
   999 is a failed effect, not a value.

## Impure components

The engine itself does no I/O or nondeterminism. Impure components (today:
`log`, `random` — the `effect` domain) call a proc on `engine.Host` that the
app provides:

```odin
value, error := engine.run(&program, engine.Host{user = &my_state, log = my_log_proc})
```

The engine validates the component's inputs before calling the host and
verifies the host's answer after. Future impure components (`http`, `db`,
...) each get a proc here — which is also what makes them mockable: the test
suite runs workflows against a recording host and asserts on the calls, the
same way the PHP prototype used Mockery.

## Component catalog

| Domain | Type | Input | Output |
|--------|------|-------|--------|
| value | `null` | — | null |
| value | `toggle` | `value` | toggle |
| value | `number` | `value` | number |
| value | `text` | `value` | text |
| value | `list` | `items` (components) | list; element type is the join of the items |
| value | `dictionary` | `entries` (name → component) | dictionary; typed per property |
| value | `noop` | — | null |
| arithmetic | `sum`, `product`, `quotient`, `remainder` | `left`, `right` (number components) | number |
| guard | `equals` | `left`, `right` (any components; deep equality) | toggle |
| guard | `greater`, `greater_or_equal`, `less`, `less_or_equal` | `left`, `right` (number components) | toggle |
| guard | `between` (strict), `between_or_equal` (inclusive) | `value`, `minimum`, `maximum` (number components) | toggle |
| guard | `is_null`, `is_toggle`, `is_number`, `is_text`, `is_list`, `is_dictionary`, `is_any` | `value` (any component) | toggle |
| guard | `positive`, `negative`, `integer` | `value` (number component) | toggle |
| guard | `divisible` | `value`, `divisor` (number components; zero divisor is an error) | toggle |
| guard | `contains`, `starts_with`, `ends_with` | `value` + `search`/`prefix`/`suffix` (text components) | toggle |
| guard | `matches` | `value` (text component), `pattern` (literal regex, checked at author time) | toggle |
| collection | `length` | `value` (text/list/dictionary component) | number (rune/element/entry count) |
| logic | `all`, `some`, `none` | `conditions` (toggle components) | toggle |
| effect | `random` | `min`, `max` (number components) | number (impure: host draws it) |
| effect | `log` | `message`, `level?` (`debug`/`info`/`warning`/`error`) | null (impure: host logs it) |
| flow | `sequence` | `steps` (any components) | value of last step |
| flow | `conditional` | `condition` (toggle), `on_pass`, `on_fail?` | branch value |
| flow | `guard` | `condition` (toggle), `message` (literal text) | null on pass; fails the run with the message otherwise |

### Validation, the engine's way

Every validation rule is a component. Predicates (the `guard` domain) output
toggles and compose through `logic` — `all` is allOf, `some` is anyOf,
`none` is noneOf, exactly the Respect Validation composition model.
Enforcement is `flow`'s `guard`: true passes and outputs null, false stops
the run with `Run_Error.Guard_Failed` and records the message on
`Engine.failed_guard_message` for the host or CLI to report. Size rules are
composed, not enumerated: `collection`'s `length` turns text, a list, or a
dictionary into a number, and the number guards do the rest — `between` over
`length` instead of a family of `length_between` components:

```json
{"type": "guard",
 "condition": {"type": "between_or_equal",
   "value": {"type": "length", "value": {"type": "text", "value": "ruthless"}},
   "minimum": {"type": "number", "value": 3},
   "maximum": {"type": "number", "value": 20}},
 "message": "the username must be 3 to 20 characters"}
```

List items and dictionary entries are components all the way down — a plain
JSON document is just the case where every one is a literal, and any item
can be computed:

```json
{"type": "list", "items": [
  {"type": "number", "value": 1},
  {"type": "sum", "left": {"type": "number", "value": 2}, "right": {"type": "number", "value": 3}}
]}
```

Semantics note vs the PHP prototype: `remainder` is a float modulo (`fmod`),
not PHP's integer-truncating `%`.

### Adding a component

The set is closed at compile time (no plugin loading) and adding one is
mechanical — one file and two registration lines:

1. Add its `Kind` in `engine/program.odin`.
2. Create `components/<domain>/<name>.odin` holding its Schema
   (`schema_<domain>_<name>`) and its five lifecycle procs:
   `validate_<domain>_<name>`, `compile_<domain>_<name>`,
   `typecheck_<domain>_<name>`, `resolve_<domain>_<name>`,
   `verify_<domain>_<name>`. A new domain is a new directory (and one import
   line in the catalog).
3. Register it in both tables in `components/catalog.odin`. The runtime
   catalog is an exhaustive enumerated array, so a missing registration is a
   compile error.
4. Impure? Give it a proc on `Host` (`engine/host.odin`) instead of doing
   I/O directly.

A future value type (a date, a vector, an ObjectId, ...) is the same recipe
plus one member in `engine.Type_Kind`.

## Binary format (`.rp`)

Version 4: sectioned pools, zero-copy on load. Little-endian throughout;
the consts section is padded to 8-byte alignment.

```
header (32 B)
  magic "RTHL" | version u16 = 4 | flags u16 | root u32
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
what each position means is the component's contract. Numbers live in the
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
