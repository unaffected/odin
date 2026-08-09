# Ruthless Engine (Odin)

A workflow/expression engine. Workflows are authored as JSON, compiled once
into a compact binary, and the binary is what the app consumes — in a game
loop or an API worker.

Compact is not a figure of speech: `examples/basics/fizzbuzz.json` is 1,033
bytes of JSON; the compiled `fizzbuzz.rp` is 164 bytes — less than half the
JSON *zipped* (370 bytes), and zipping the binary only inflates it (229
bytes). The `.zip` files beside it exist to make that comparison honest.

## Getting started

Build the CLI and run the test suite:

```sh
odin build cli -out:bin/ruthless
odin test tests
```

Compile a document and run the program:

```sh
$ ./bin/ruthless compile examples/basics/fizzbuzz.json
compiled examples/basics/fizzbuzz.json -> examples/basics/fizzbuzz.rp (3 nodes, 164 bytes)

$ ./bin/ruthless run examples/basics/fizzbuzz.rp
15
```

`run` also accepts a `.json` document directly and compiles it in memory.
Full usage:

```
ruthless compile <schema.json> [-o <program.rp>] [--provenance <program.prov>]
ruthless save <schema.json | program.rp> [key]
ruthless run <program.rp | schema.json | redis key> [--provenance <program.prov>] [--workspace <workspace.db>] [--json]
```

### Programs in Redis

A compiled program is a self-contained byte string, so it can live in any
key-value store and execute exactly as stored — no transformation on either
side. `docker-compose.yml` runs [Dragonfly](https://www.dragonflydb.io/)
(Redis-compatible) to demonstrate:

```sh
$ docker compose up -d
$ ./bin/ruthless save examples/basics/fizzbuzz.json
saved examples/basics/fizzbuzz.json -> redis key "fizzbuzz" (164 bytes)
$ ./bin/ruthless run fizzbuzz
15
```

`save` compiles a `.json` schema (or validates an existing `.rp` program) and
stores the bytes under the file's stem, or an explicit key if you give one.
`run` treats any name that doesn't end in `.json` or `.rp` as a redis key.
The server defaults to `127.0.0.1:6379`; set `RUTHLESS_REDIS` to override.

### Piping output

`--json` prints the produced value as JSON on stdout; logs go to stderr, so
the output pipes clean:

```sh
$ ./bin/ruthless run examples/data/inventory.rp --json | jq .
[
  {
    "uuid": "019fe73c-4cde-7fa3-9d0f-19907ab5d010",
    "values": {
      "name": "gadget",
      "quantity": 12
    }
  }
]
```

### Data workflows

Programs that use the data tasks (`resource.*`, `field.*`, `index.*`,
`record.*`) run against a SQLite workspace file. The CLI opens one only
when the program actually contains a data task — default
`.workspaces/workspace.db` in the current directory, created on first use;
`--workspace <path>` picks another file. `examples/data/inventory.rp` above
is exactly that — and it is safe to run over and over: it *ensures* its
resource, fields, and index exist (created on the first run, found on every
later one), upserts its records, and returns a `record.find`. Run it twice
and the quantities grow. `examples/data/leaderboard.rp` is the fuller
application: every run registers a new player with a random score and
returns the running top five.

### Error reporting

Author-time problems come back all at once, each with its JSON path:

```
error: broken.json: the schema has 2 problems.

  $.steps[0]
    The "message" field of "effect.log" is missing.

  $.steps[1].left
    The "left" field of "number.sum" must produce a number, but "value.text" produces text.
```

At run time, pass `--provenance` (written at compile time) to have failures
blamed on the authored task and document path instead of a bare node index.

## Writing documents

A document is a tree of tasks. Every field that takes a value takes a
*task* — a plain JSON literal is just the case where that task is
`value.number` or `value.text`, and any item can be computed:

```json
{"type": "value.list", "items": [
  {"type": "value.number", "value": 1},
  {"type": "number.sum", "left": {"type": "value.number", "value": 2}, "right": {"type": "value.number", "value": 3}}
]}
```

Predicates output toggles and compose through `logic`; enforcement is
`flow.guard`, and size rules are composed, not enumerated — `value.length`
turns text, a list, or a dictionary into a number, and the number guards do
the rest:

```json
{"type": "flow.guard",
 "condition": {"type": "guard.between_or_equal",
   "value": {"type": "value.length", "value": {"type": "value.text", "value": "ruthless"}},
   "minimum": {"type": "value.number", "value": 3},
   "maximum": {"type": "value.number", "value": 20}},
 "message": "the username must be 3 to 20 characters"}
```

The `examples/` directory is organized by theme — `basics/` (pure
computation), `validation/`, `requests/`, and `data/` (re-runnable
applications over a workspace) — with its own
[README](examples/README.md) walking each one.

## Vocabulary

| Term | Meaning |
|------|---------|
| **Schema** | A task's declarative half, shaped like an MCP tool: id, name, description, input, output. Also the authored JSON document those schemas validate. |
| **Task** | One node in an authored document (`number.sum`, `effect.log`, `flow.conditional`, ...). |
| **Report** | Every problem a document has, collected in one pass, each with its JSON path. |
| **Program** | The compiled binary artifact (`.rp`): flat node table + string table. |
| **Engine** | Runs a program and produces a **Value** (null, toggle, number, text, list, or dictionary). |
| **App** | The procs the application supplies for impure tasks (log, http, data storage, record-service checks, DNS/reachability). |
| **Workspace** | A self-describing SQLite file the data tasks run against. |
| **Finding** | One structured validation result — `path`, `rule`, `negated`, `parameters`. Locale-free data; the `messages` package renders it into a sentence. |
| **Alias** | A task declared as another task with inputs pre-bound (`number.is_number` = `value.is_type` + `kind: "number"`). Compiles away completely — byte-identical to the primitive. |
| **Provenance** | The authored task id and document path per emitted node. A side artifact of the authoring build; absent from serving binaries. |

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
| value | `value.is_type` | `value` (any task), `kind` (choice: `null`/`toggle`/`number`/`text`/`list`/`dictionary`/`any`) | toggle |
| value | `value.length` | `value` (text/list/dictionary task) | number (rune/element/entry count) |
| value | `value.get` | `value`, `path`, `fallback?` (resolved when the path misses) | the value at that path |
| value | `value.verify` | `value`, `schema` (MCP-shaped dictionary) | the value, refined to the schema's type; findings + `.Verification_Failed` on mismatch |
| value | `value.in_set` | `value`, `set` (list task) | toggle |
| value | `value.empty`, `value.not_empty` | `value` | toggle |
| number | `number.sum`, `number.product`, `number.quotient`, `number.remainder` | `left`, `right` (number tasks) | number |
| number | `number.positive`, `number.negative`, `number.integer`, `number.finite` | `value` (number task) | toggle |
| number | `number.multiple_of` | `value`, `divisor` (number tasks; zero divisor is an error) | toggle |
| number | `number.odd`, `number.leap_year` | `value` (number task) | toggle |
| number | `number.sign` | `value` (number task) | text (`"positive"`, `"negative"`, or `"zero"`) |
| text | `text.contains`, `text.starts_with`, `text.ends_with` | `value` + `search`/`prefix`/`suffix` (text tasks) | toggle |
| text | `text.matches` | `value` (text task), `pattern` (literal regex, checked at author time) | toggle |
| text | `text.replace` | `text`, `match`, `replacement` (text tasks), `all?` (toggle literal, default false) | text |
| text | `text.casing` | `value`, `casing` (choice: `upper`/`lower`/`title`) | toggle |
| text | `text.charset` | `value`, `class` (choice: `alpha`, `alphanumeric`, `digit`, `hex`, `base64`, `punctuation`, `whitespace`, `printable`, `vowel`, `consonant`, `control`, `graphical`) | toggle |
| text | `text.trimmed`, `text.not_blank` | `value` (text task) | toggle |
| text | `text.checksum` | `value`, `algorithm` (choice: `luhn`, `mod11`, `mod97`, `verhoeff`, `ean13`, `cpf`, `cnpj`, `bsn`, `pesel`, `nip`, `nif`) | toggle |
| text | `text.parse_date` | `value`, `fallback?` | dictionary (the parsed date's parts) |
| text | the validator catalog (`text.email`, `text.uuid`, `text.credit_card`, `text.iban`, `text.cpf`, ...) | `value` (text task) | toggle — see `docs/validator-dispositions.md` |
| list | `list.reduce` | `list`, `initial`, `callback` (tasks) | the folded value |
| list | `list.map`, `list.filter` | `list`, `callback` (`$callback.element` / `$callback.index` in context) | list |
| list | `list.each` | `list`, `callback` (toggle) | toggle — resolves every element, no early exit |
| list | `list.sorted` | `list`, `direction` (choice: `ascending`/`descending`) | toggle |
| list | `list.unique` | `list` | toggle |
| list | `list.contains_all`, `list.contains_any` | `list`, `values` | toggle |
| guard | `guard.equal` | `left`, `right` (any tasks; deep equality) | toggle |
| guard | `guard.greater`, `guard.greater_or_equal`, `guard.less`, `guard.less_or_equal` | `left`, `right` (number tasks) | toggle |
| guard | `guard.between` (strict), `guard.between_or_equal` (inclusive) | `value`, `minimum`, `maximum` (number tasks) | toggle |
| logic | `logic.all`, `logic.some`, `logic.none` | `conditions` (toggle tasks) | toggle |
| logic | `logic.not` | `condition` (toggle task) | toggle |
| flow | `flow.sequence` | `steps` (any tasks) | value of last step |
| flow | `flow.conditional` | `condition` (toggle), `on_pass`, `on_fail?` | branch value |
| flow | `flow.guard` | `condition` (toggle), `message` (literal text) | null on pass; fails the run with the message otherwise |
| context | `context.get`, `context.set`, `context.exists`, `context.type` | `key` (text task), ... | reads/writes the run context |
| request | `request.send` | `request` (a Request-shaped dictionary task) | the response value (impure: app performs it) |
| request | `request.header_get`, `request.header_set` | `message`, `name`, ... | header read/write, case-insensitive |
| request | `request.create`, `request.get`, `request.post`, `request.put`, `request.patch`, `request.delete` | `method`/`url`/`headers?`/`body?` | Request-shaped dictionary (composites) |
| codec | `codec.json_parse` | `text`, `fallback?` (resolved when the text is not valid JSON) | the parsed value |
| codec | `codec.json_print` | `value` | JSON text |
| effect | `effect.random` | `min`, `max` (number tasks) | number (impure: app draws it) |
| effect | `effect.log` | `message`, `level?` (`debug`/`info`/`warning`/`error`) | null (impure: app logs it) |
| validate | `validate.rule` | `check` (toggle), `path` (text task), `rule` (literal), `negated?`, `parameters?` | toggle; appends a Finding when it fails |
| validate | `validate.field` | `checks` (toggle tasks) | toggle; bail-per-field — stops at the first failure |
| validate | `validate.record` | `fields` (toggle tasks) | toggle; collects across fields without bailing |
| validate | `validate.service` | `resource` (literal), `checks` (dictionary tasks) | toggle (impure: one batched app call per resource) |
| validate | `validate.dns_resolves`, `validate.reachable` | `value` (text task) | toggle (impure: app answers; fails closed) |
| resource | `resource.create` | `name` (text task) | `{uuid, name}` (impure: the app's data capability owns storage) |
| resource | `resource.get`, `resource.find` | `resource` (uuid text task) / nothing | the definition with its fields / list of `{uuid, name}` |
| resource | `resource.update`, `resource.delete` | `resource`, `name` (rename is metadata-only, never DDL) | updated identity / null |
| field | `field.create` | `resource`, `name` (text tasks), `kind` (`text`/`toggle`/`number`), `required?` | `{uuid, name, kind, required}` |
| field | `field.get`, `field.find` | `resource`, `field` (uuid text tasks) | one definition / list of definitions |
| field | `field.update` | `field`, `name?`, `kind?` (kind change = all-or-nothing copy-rebuild) | null |
| field | `field.delete` | `field` (uuid text task) | null |
| index | `index.create`, `index.delete` | `resource`, `name`, `fields` (list task) / `index` | `{uuid, name}` / null — real storage indexes |
| record | `record.create`, `record.update` | `resource`, `values` (dictionary task), + `record` for update | the stored record `{uuid, values}` |
| record | `record.get`, `record.find` | `resource`, `record` / `conditions?`, `order_by?`, `limit?`, `offset?` | one record / list of records |
| record | `record.delete`, `record.count` | `resource`, `record` / `resource` | null / number |

`text.charset`'s hexadecimal class is spelled `hex`, not `hexadecimal` —
`"class": "hexadecimal"` is refused at author time. The *alias* is named
`text.hexadecimal` (aliases are named for readers, classes for the engine),
so authors write either `{"type": "text.hexadecimal", "value": ...}` or
`{"type": "text.charset", "value": ..., "class": "hex"}`.

Semantics note vs the PHP prototype: `number.remainder` is a float modulo
(`fmod`), not PHP's integer-truncating `%`.

### Validation, the engine's way

Every validation rule is a task. Predicates (the `guard` module) output
toggles and compose through `logic` — `logic.all` is allOf, `logic.some` is
anyOf, `logic.none` is noneOf, exactly the Respect Validation composition
model. Enforcement is `flow.guard`: true passes and outputs null, false
stops the run with `Run_Error.Guard_Failed` and records the message on
`Engine.failed_guard_message` for the app or CLI to report.

Stopping the run is only one of the two answers. The other is **collecting**:
`validate.rule` turns a failing predicate into an `engine.Finding` (`path`,
`rule`, `negated`, `parameters`) instead of a run error, so a whole record's
problems come back in one pass; `validate.field` bails after a field's first
failure, `validate.record` does not bail between fields, and
`validate.service` batches every storage-backed check for a resource into a
single app call. Findings are locale-free data — the `messages` package
renders them, resolving each template through field override → application
override → locale catalog → rule default → fallback.

Untrusted values get `value.verify(value, schema)`: it hands the value
through on a match and fails the run with findings on a mismatch. A literal
schema is compiled into flat operand words (nothing is interpreted at run
time) and refines the task's output type, so downstream typechecking
survives an impure call.

Three guides go deeper:

- [`docs/validation.md`](docs/validation.md) — the author-facing guide:
  findings, the rule bridge, ordering, rendering, verify, service checks.
- [`docs/resource-rules-contract.md`](docs/resource-rules-contract.md) — the
  fixed resource ↔ rules contract, with a full worked example.
- [`docs/validator-dispositions.md`](docs/validator-dispositions.md) — every
  Respect Validation rule, mapped to its task or recorded as rejected.

## How it works

### Lifecycle

Every task implements the same five stages, and each stage is one proc.
Validation guards a task's **inputs**; verification guards its
**outputs** — which matters most where the output can be unexpected, i.e.
every answer an app gives an impure task:

| Stage | Proc | When | Question it answers |
|-------|------|------|---------------------|
| **validate** | `validate_<name>` | author time | Do the inputs match the input schema? |
| **compile** | `compile_<name>` | author time | What nodes does this task emit? |
| **typecheck** | `typecheck_<name>` | load time | Does this binary uphold every invariant? |
| **resolve** | `resolve_<name>` | run time | What value does this task output? |
| **verify** | `verify_<name>` | run time | Does the output match the output schema? |

### Types

Output types are structural and use the platform names: `Null`, `Toggle`,
`Number`, `Text`, `List`, `Dictionary` — plus `Any` for the cases that are
genuinely unknowable statically. A list knows its element type (the join of
what its items output — `[number, sum]` is a list of numbers, never a list
of "anything"); a dictionary knows the name and type of every property.
`Any` appears only where types truly diverge, such as a conditional whose
branches disagree — it is never a shortcut.

### Safety model

Checks happen at three layers — inputs at author time, structure at load
time, outputs at run time:

1. **Author time (validate the inputs).** Pass one walks the whole tree
   against each task's input schema — unknown tasks, missing and
   unknown fields, wrong field shapes, and static type checks (`number.sum`
   operands must produce numbers, a `flow.conditional`'s condition must
   produce a toggle, ...). Every problem lands in the Report, not just the
   first, and a task that already failed is poisoned so one mistake reads
   as one problem. Pass two (emit) runs only on a clean report, so it
   cannot fail.
2. **Load time (typecheck the artifact).** The engine never trusts program
   bytes. `engine.load` checks magic/version, bounds-checks every index, and
   re-establishes every node's output type. Nodes are stored in postorder and
   every child index must be strictly less than its parent's, so cycles and
   infinite resolution are impossible by construction.
3. **Run time (resolve, then verify the outputs).** Resolution returns
   `(Value, Run_Error)` — no panics. After every resolution the engine runs
   the task's `verify` proc, checking the value actually produced
   against the output schema. Division/modulo by zero is an error, and every
   impure task calls through the `App`, whose answer is checked before
   resolution continues — an app that says it drew random(1, 6) and answers
   999 is a failed effect, not a value.

### Impure tasks

The engine itself does no I/O or nondeterminism. Impure tasks (`effect.log`,
`effect.random`, `request.send`, `validate.service`,
`validate.dns_resolves`, `validate.reachable`, and the data tasks) call a
proc on `engine.App` that the app provides:

```odin
value, error := engine.run(&program, engine.App{user = &my_state, log = my_log_proc})
```

The engine validates the task's inputs before calling the app and
verifies the app's answer after. The data tasks go through `App.data`, and
`workspace.data_bridge(opened)` is the one-line registration that backs
them with a SQLite workspace — the CLI and the test suite both use it.
Each proc is also what makes an impure task mockable: the test suite runs
workflows against a recording app and asserts on the calls, the same way
the PHP prototype used Mockery.

### Layout

```
engine/      Runtime: program format, loader/typecheck, resolver, output verification. What a game links.
schema/      Compilation machinery: Schema, Report, messages, validate/emit passes.
messages/    The rendering layer: findings -> sentences, with overrides, locales and labels.
workspace/   The SQLite workspace: create/open/close, metadata catalog, and data_bridge -> engine.Data.
sqlite/      Minimal SQLite binding the workspace sits on.
tasks/       THE task catalog — one package per module, one file per task, ids dot-namespaced by module.
             Each module's aliases.odin declares its partial-application aliases as data:
  value/        value.noop, value.null, value.toggle, value.number, value.text, value.list, value.dictionary,
                value.is_type, value.length, value.get, value.verify, value.in_set, value.empty, value.not_empty
                aliases: value.is_null, value.is_toggle
  number/       number.sum, number.product, number.quotient, number.remainder,
                number.positive, number.negative, number.integer, number.multiple_of,
                number.finite, number.odd, number.sign, number.leap_year
                aliases: number.is_number, number.whole, number.even
  text/         text.contains, text.starts_with, text.ends_with, text.matches, text.replace,
                text.casing, text.charset, text.trimmed, text.checksum, text.parse_date, text.not_blank,
                text.credit_card, text.iban, text.isbn, text.imei, text.ip, text.ip_v6, text.domain,
                text.country_code, text.currency_code, text.language_code, text.postal_code, text.json,
                text.cpf, text.cnpj, text.bsn, text.pesel, text.nip, text.nif
                aliases: text.email, text.uuid, text.slug, text.url, text.tld, text.ip_v4, text.ip_cidr,
                text.hex_color, text.mac_address, text.semantic_version, text.phone, text.bic, text.time,
                text.roman_numeral, text.subdivision_code, text.yes, text.no, text.length, text.is_text,
                text.alpha, text.alphanumeric, text.digit, text.hexadecimal, text.base64, text.lowercase,
                text.uppercase, text.title_case, text.vowel, text.consonant, text.punctuation,
                text.whitespace, text.printable, text.graphical, text.control
  list/         list.reduce, list.map, list.filter, list.each, list.sorted, list.unique,
                list.contains_all, list.contains_any
                aliases: list.get, list.is_list, list.length
  dictionary/   aliases only: dictionary.get, dictionary.is_dictionary, dictionary.length
  guard/        guard.equal, guard.greater, guard.greater_or_equal, guard.less, guard.less_or_equal,
                guard.between, guard.between_or_equal
  logic/        logic.all, logic.some, logic.none, logic.not
  flow/         flow.sequence, flow.conditional, flow.guard
  context/      context.get, context.set, context.exists, context.type
  request/      request.send, request.header_get, request.header_set,
                request.create, request.get, request.post, request.put, request.patch, request.delete
  codec/        codec.json_parse, codec.json_print
  effect/       effect.log, effect.random
  validate/     validate.rule, validate.field, validate.record,
                validate.service, validate.dns_resolves, validate.reachable
  resource/     resource.create, resource.get, resource.find, resource.update, resource.delete
  field/        field.create, field.get, field.find, field.update, field.delete
  index/        index.create, index.delete
  record/       record.create, record.get, record.find, record.update, record.delete, record.count
compiler/    `compile` — the public document → program entry point.
cli/         `ruthless compile` and `ruthless run` — see Getting started.
tests/       The whole test suite: runtime, format, and pipeline tests in one package.
examples/    Sample documents by theme: basics/, validation/, requests/, data/ — see examples/README.md
docs/        The platform guides:
               validation.md               validation, verification and rendering, author-facing
               resource-rules-contract.md  the fixed resource <-> rules integration contract
               validator-dispositions.md   every Respect Validation rule, mapped or rejected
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
4. Impure? Give it a proc on `App` (`engine/app.odin`) instead of doing
   I/O directly.

A future value type (a date, a vector, an ObjectId, ...) is the same recipe
plus one member in `engine.Type_Kind`.

### Binary format (`.rp`)

Version 6: a section directory, zero-copy on load. Little-endian
throughout; each section is aligned to its element.

```
header (16 B)
  magic "RTHL" | version u16 = 6 | flags u16 | root u32
  section_count u16 | reserved u16

directory, section_count entries of 12 B:
  id u16 | reserved u16 | offset u32 | length u32

sections
  Nodes         8 B each: kind u8 | flags u8 | count u16 | first u32
  Operands      u32 pool, tagged in the top 2 bits:
                  00 node ref | 01 const ref | 10 string ref | 11 immediate
                payload = low 30 bits
  Consts        f64[], 8-byte aligned, deduplicated at encode time
  String_Table  (offset u32, length u32)[] into String_Blob
  String_Blob   UTF-8 bytes
  Attributes    u8 per node: what typecheck learned
```

**A reader skips section ids it does not know.** That is the point of the
directory: new sections — imports, source spans, docs — cost no version
bump. An empty section is omitted; a missing section reads as empty.
Sections may not overlap, and no bytes may follow the last one.

A node's operands are the contiguous pool slice `[first, first+count)`;
what each position means is the task's contract. Numbers live in the
const pool (small non-negative integers ride as immediates); toggles and
log levels are immediates. Optional inputs are simply absent operands —
`count` tells.

The program is a **DAG, not a tree**: the builder interns nodes by
`(kind, flags, operands)`, so writing the same subtree twice compiles to
one node with two parents. Postorder makes this free of extra proof — a
reused node always sits below every parent that refers to it.

#### Attributes

One byte per node, holding what the load-time typecheck derived so the
runtime never derives it again:

| bits | meaning |
| --- | --- |
| 0-2 | static output `Type_Kind` |
| 3 | transitively pure — no app, context, frames, or randomness |
| 4 | verify elidable — the task is pure, so its output needs no run-time check |
| 5 | run-state determined — reads context and frames but changes nothing, so its value may be reused while the run state holds still |

A program carrying no attributes still runs; every reader answers
conservatively, so it is slower and never wrong.

#### Loading and trust

`load(data, trust, ownership)`.

Both trust modes always check magic, version, directory bounds, section
alignment, and string spans — those govern the casts that follow, so
skipping them would turn a truncated file into a wild read. `.Untrusted`
(the default) additionally typechecks, and cross-checks the attributes
and capability bits against what it derives: a program does not get to
describe itself into privileges. `.Trusted` skips the typecheck and is a
statement about **provenance** — bytes this process just compiled, or
bytes whose origin was authenticated — never about a flag inside the
bytes. `compile` uses it for the load of its own fresh output, which is
what keeps compilation from typechecking every schema twice.

`ownership` says what the program may do with an aligned buffer:
`.Owned` hands it over (destroy frees it), `.Borrowed` lends it, and
`.Mapped` lends it back through `Program.release` — so a program can run
straight out of a memory mapping without the engine owning any mapping
code. An unaligned buffer is always copied, and the copy is always owned.

Corrupt bytes fail closed with nothing leaked.
