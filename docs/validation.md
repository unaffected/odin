# Validation

Validation is how the platform says "this value is wrong" without stopping.
Every rule is an ordinary task; every failure is a piece of structured data;
every sentence is produced at the edge, in the reader's language.

Three things are distinct and this document keeps them apart:

| | Question | Failure mode |
|---|---|---|
| **validation** | Are these authored inputs well-formed? | a Report of problems, at author time |
| **verification** (`value.verify`) | Is this untrusted *output* the shape we were promised? | `Run_Error.Verification_Failed` + findings |
| **record validation** (`validate.*`) | Is this record acceptable? | a finding bag; the run itself succeeds |

## The finding

```odin
Finding :: struct {
    path:       string,           // "email", "shipping.address", "items.2.quantity"
    rule:       string,           // "required", "min_length", "email", "unique"
    negated:    bool,             // produced under a not-wrapper
    parameters: map[string]Value, // {"min": 18}
}
```

Locale-free by construction: no sentence, no label, no locale. Findings
accumulate on `engine.Engine.findings` during a run and are read after it.
The bag is yours until you call `engine.destroy_findings`.

Every producer in the platform emits this one shape: `validate.rule`,
`value.verify`, and author-time schema problems alike.

## The rule bridge

`validate.rule` is the only bridge from a predicate to a finding. It takes
any toggle-producing task and turns "false" into a finding instead of into a
failed run:

```json
{"type": "validate.rule",
 "check": {"type": "guard.greater_or_equal",
   "left": {"type": "context.get", "key": {"type": "value.text", "value": "age"}},
   "right": {"type": "value.number", "value": 18}},
 "path": {"type": "value.text", "value": "age"},
 "rule": "min",
 "parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 18}}}}
```

- `check` — the predicate. Anything that produces a toggle: a guard, a
  catalog validator (`text.email`, `text.cpf`), `logic.all` over several.
- `path` — a *task*, not a literal, so callers can compute it (see indexed
  paths below).
- `rule` — the rule id. It selects the message template and it is what an
  application keys overrides on. Keep it short and stable.
- `negated` — optional. `true` inverts the expectation: the rule passes when
  the check is false. `"not blank"` is the `blank` check, negated — and the
  renderer speaks the template's negated form.
- `parameters` — optional, a dictionary task. Whatever the sentence needs to
  interpolate.

The node outputs the pass/fail toggle, so a rule composes like any other
predicate — under `logic.all`, under `flow.conditional`, inside a
`list.each` callback.

### Conditional rules

There is no `required_if` task. It is `flow.conditional` over a rule:

```json
{"type": "flow.conditional",
 "condition": {"type": "guard.equal",
   "left": {"type": "context.get", "key": {"type": "value.text", "value": "is_business"}},
   "right": {"type": "value.toggle", "value": true}},
 "on_pass": {"type": "validate.rule", "rule": "required_if", "...": "..."},
 "on_fail": {"type": "value.toggle", "value": true}}
```

`on_fail` answers `true` — "nothing to say about this field" — so the
surrounding field chain keeps going.

### Indexed paths over lists

`list.each` resolves every element (no early exit), so element rules collect
one finding per bad element. Build the path from the callback's index:

```json
{"type": "list.each",
 "list": {"type": "context.get", "key": {"type": "value.text", "value": "items"}},
 "callback": {"type": "validate.rule",
   "check": {"type": "guard.greater_or_equal",
     "left": {"type": "value.get",
       "value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.element"}},
       "path": {"type": "value.text", "value": "quantity"}},
     "right": {"type": "value.number", "value": 1}},
   "path": {"type": "text.replace",
     "text": {"type": "value.text", "value": "items.INDEX.quantity"},
     "match": {"type": "value.text", "value": "INDEX"},
     "replacement": {"type": "codec.json_print",
       "value": {"type": "context.get", "key": {"type": "value.text", "value": "$callback.index"}}}},
   "rule": "min",
   "parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 1}}}}}
```

Findings come out at `items.0.quantity`, `items.1.quantity`, ... — the same
path grammar `value.verify` uses for list elements. No new task and no new
runtime Kind was needed for indexed paths.

## Grouping: bail-per-field, collect-per-record

- **`validate.field`** takes one field's rules in document order and stops
  at the first failure. An empty `name` reports `required`, not `required`
  *and* `min_length` *and* `matches` — one cause, one sentence. It compiles
  to a right-nested `flow.conditional` chain; a single-check field compiles
  to the check alone.
- **`validate.record`** takes one entry per field and does *not* bail: it
  compiles to `logic.all`, which resolves every child unconditionally, so
  one pass collects every field's first problem.

### Ordering

The bag's order is deterministic and is part of the contract:

1. fields in document order,
2. rules within a field in document order (only the first failing one
   appears),
3. elements of a list in index order,
4. service checks in the order authored on their `validate.service` node.

Two runs over the same record produce the same bag, in the same order, with
the same parameters. Nothing sorts by severity, and nothing dedupes.

## Rendering

`messages.render(finding, options)` turns one finding into one sentence.
Templates resolve highest-priority-first:

1. **field override** — `options.field_overrides["path/rule"]`
2. **application override** — `options.application_overrides["rule"]`
3. **locale catalog** — the `Catalog` in `options.catalogs` whose `locale`
   matches `options.locale`
4. **rule default** — `messages.defaults["rule"]`, seeded by
   `messages/catalog.odin` (about 45 rules ship with one)
5. **fallback** — `"The {field} is invalid ({rule})."`

Each layer carries a `message` and a `negated` form, and a negated finding
asks each layer for its negated text independently: a layer whose negated
text is empty is silent, and resolution falls through to the *next* layer's
negated text, never back to the same layer's ordinary message.

Placeholders: `{field}` is `options.labels[path]` or the path itself,
`{rule}` is the rule id, and every other `{name}` is
`finding.parameters[name]`. An unknown placeholder renders literally; a
malformed template never panics.

```odin
options := messages.Options {
    locale                = "pt-BR",
    labels                = labels,                // "document" -> "CPF"
    field_overrides       = field_overrides,       // "name/required" -> "Please tell us your {field}."
    application_overrides = application_overrides, // "min" -> "You must be at least {min}."
    catalogs              = catalogs[:],           // pt-BR: "cpf" -> "O {field} deve ser um CPF válido."
}
for finding in running.findings {
    append(&sentences, messages.render(finding, options, allocator))
}
```

One `Options` serves the whole bag; different findings resolve at different
layers. See `tests/round_test.odin`'s
`test_round_end_to_end_validation_program` for all four layers exercised in
a single render pass.

## Verification: `value.verify`

`value.verify(value, schema)` is the opt-in gate on untrusted values — a
host response, a parsed payload, anything from outside. It hands the value
through unchanged on a match; on a mismatch it appends one finding per
problem (rules `type`, `required`, `schema_invalid`, paths like
`$.items.1.quantity`) and fails the run with `.Verification_Failed`.

Schemas are ordinary dictionary values in the MCP shape:

```json
{"type": "object",
 "properties": {"name": {"type": "string"}, "age": {"type": "number"}},
 "required": ["name"]}
```

**Static** (the whole schema subtree is `value.*` literals): the schema is
read at author time and compiled into flat operand words. The node's `flags`
are 0, no dictionary or list node survives, and the schema's own vocabulary
(`object`, `properties`, `required`) never reaches the string table — the
run interprets nothing. A literal schema that is not a schema is an
authoring error, reported with the rule `invalid_verify_schema`.

**Dynamic** (the schema comes from context, a fetch, a resource
definition): the node keeps a schema node ref (`flags == 1`) and the walk
happens at run time. A schema that turns out not to be a schema appends a
`schema_invalid` finding at the verify path and fails the run — never a
silent pass.

Both paths produce identical findings for identical mismatches. That
equivalence is asserted directly, bag against bag, in `tests/verify_test.odin`.

**Refinement.** With a static schema, verify's output type *is* the schema's
type. Downstream tasks typecheck against it at author time, so static typing
survives an impure call:

```json
{"type": "number.sum",
 "left": {"type": "value.verify", "value": {"...": "..."},
          "schema": {"type": "value.dictionary", "entries": {"type": {"type": "value.text", "value": "number"}}}},
 "right": {"type": "value.number", "value": 1}}
```

Change that schema to `"string"` and the document stops compiling. The
author hears about it at author time, not in production.

## Service-backed rules

`exists`, `unique` and `references` need storage, so they go through the
host — batched:

```json
{"type": "validate.service",
 "resource": "users",
 "checks": [
   {"type": "value.dictionary", "entries": {
     "rule":  {"type": "value.text", "value": "unique"},
     "field": {"type": "value.text", "value": "email"},
     "path":  {"type": "value.text", "value": "email"},
     "value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}}}
 ]}
```

One node, one resource, one host call, however many checks:

```odin
service :: proc(user: rawptr, resource: string, checks: []engine.Service_Check) -> (passed: []bool, ok: bool)
```

The host answers one toggle per check, in order. Each false answer becomes a
finding at that check's `path`, with that check's `rule` and `parameters`.

**Fail-closed.** A nil `service` proc, `ok = false`, or an answer whose
length does not match the batch fails the run (`.Missing_Capability`,
`.Effect_Failed`). A validator that cannot be run never reports success.

`validate.dns_resolves` and `validate.reachable` are the same bargain for
network checks: host procs, fail-closed, one call each.

## The validator catalog

Roughly 35 named validators ship as aliases and composites over the kernel
(`text.matches`, `text.checksum`, `value.in_set`, `codec.json_parse`, ...):
`text.email`, `text.uuid`, `text.credit_card`, `text.iban`, `text.cpf`,
`text.country_code`, and the rest. They are ordinary tasks — put one in a
`validate.rule`'s `check` and give the rule the validator's short name.

`docs/validator-dispositions.md` is the index: every entry in the Respect
Validation catalog, mapped to the task that implements it (alias,
composite, kernel primitive) or recorded as deliberately rejected with the
reason. A test enforces that the table stays exhaustive.
