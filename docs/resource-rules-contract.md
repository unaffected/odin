# The resource-rules contract

This document fixes the integration contract between a **resource
definition** (a data-platform concept: a named record type with fields) and
the engine's validation machinery. It is the shape both sides agree on.

**Ownership boundary.** The data-platform plan owns *where* rules are
declared (which resource definition file, which field), *when* their
programs are compiled (on definition save, on migration, at boot) and *when*
they run (before a write, on a draft, on demand). This document owns the
*shapes*: how a rule is expressed as authored data, what it compiles to,
what a run produces, and how that is rendered. Nothing here changes when the
data-platform plan changes its answers to the "where" and "when" questions.

## The five commitments

1. **Rules are ordinary task compositions.** A rule is not a new kind of
   thing. It is a `validate.rule` node wrapping any toggle-producing task —
   a guard, a catalog validator, a composed predicate — attached to a field
   of a resource definition as authored JSON. Everything in the task catalog
   is available to a rule, and nothing in a rule is available only to rules.
2. **One validation program per resource.** Every rule on every field of a
   resource compiles into a single program whose root is `validate.record`.
   Programs are compiled at author time and run before a write. There is no
   per-write rule interpretation: at run time there are only nodes.
3. **Results are finding bags, never exceptions.** A run produces
   `engine.Finding` values (`path`, `rule`, `negated`, `parameters`) in the
   engine's bag, plus a toggle telling the caller whether the record is
   valid. A failing record is a normal, complete run — the caller reads the
   bag. Findings are locale-free data; no prose is produced at run time.
4. **Service checks batch per resource.** Every rule that needs storage
   (`exists`, `unique`, `references`) for one resource compiles into a
   single `validate.service` node, so the host is asked once per resource
   per run, no matter how many such rules the author wrote. The host
   contract is fail-closed on three branches, never a silent pass: no
   `service` proc is `.Missing_Capability`, `ok = false` is
   `.Missing_Capability`, and an answer batch whose length differs from the
   batch of checks it was given is `.Effect_Failed` — the answers cannot be
   matched to the checks that produced them, so the run is refused rather
   than an alignment guessed.
5. **Messages render through the messages package.** Findings become
   sentences only at the edge, via `messages.render`, resolving in this
   order: field override → application override → locale catalog → rule
   default → hardcoded fallback. The serving binary carries none of it.

## Worked example: the `users` resource

Resource `users`, two fields:

- `email` — required, must be an email address, must be unique.
- `age` — must be a number, minimum 18.

### 1. The authored rules

Whatever surface the data platform gives an author (a definition file, a
form, an API), it produces exactly this document — one `validate.field` per
field in document order, then one `validate.service` for the resource:

```json
{
  "type": "validate.record",
  "fields": [
    {"type": "validate.field", "checks": [
      {"type": "validate.rule",
       "check": {"type": "guard.greater",
         "left": {"type": "value.length", "value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}},
         "right": {"type": "value.number", "value": 0}},
       "path": {"type": "value.text", "value": "email"},
       "rule": "required"},
      {"type": "validate.rule",
       "check": {"type": "text.email", "value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}},
       "path": {"type": "value.text", "value": "email"},
       "rule": "email"}
    ]},
    {"type": "validate.field", "checks": [
      {"type": "validate.rule",
       "check": {"type": "number.is_number", "value": {"type": "context.get", "key": {"type": "value.text", "value": "age"}}},
       "path": {"type": "value.text", "value": "age"},
       "rule": "number"},
      {"type": "validate.rule",
       "check": {"type": "guard.greater_or_equal",
         "left": {"type": "context.get", "key": {"type": "value.text", "value": "age"}},
         "right": {"type": "value.number", "value": 18}},
       "path": {"type": "value.text", "value": "age"},
       "rule": "min",
       "parameters": {"type": "value.dictionary", "entries": {"min": {"type": "value.number", "value": 18}}}}
    ]},
    {"type": "validate.service",
     "resource": "users",
     "checks": [
       {"type": "value.dictionary", "entries": {
         "rule": {"type": "value.text", "value": "unique"},
         "field": {"type": "value.text", "value": "email"},
         "path": {"type": "value.text", "value": "email"},
         "value": {"type": "context.get", "key": {"type": "value.text", "value": "email"}}}}
     ]}
  ]
}
```

The record under validation is the run context: each field is one
`context.get`. Nothing else is injected.

### 2. The compiled program

37 nodes, postorder, root 36. `validate.record`, `validate.field`,
`text.email` and `number.is_number` are all authoring conveniences — none of
them exists at run time:

```
 0: Text              "email"                    (path literal)
 1: Context_Get       #0
 2: Length            #1
 3: Number            0
 4: Greater           #2, #3                     -- required's predicate
 5: Text              "email"
 6: Rule              #4, #5, "required", 0      -- validate.rule
 7: Text              "email"
 8: Context_Get       #7
 9: Matches           #8, "^[A-Za-z0-9._%+-]+@..."  -- text.email erased to text.matches
10: Text              "email"
11: Rule              #9, #10, "email", 0
12: Toggle            false
13: Conditional       #6, #11, #12               -- validate.field's bail chain
14: Text              "age"
15: Context_Get       #14
16: Is_Type           #15, number                -- number.is_number erased to value.is_type
17: Text              "age"
18: Rule              #16, #17, "number", 0
19: Text              "age"
20: Context_Get       #19
21: Number            18
22: Greater_Or_Equal  #20, #21
23: Text              "age"
24: Number            18
25: Dictionary        "min": #24                 -- the finding's parameters
26: Rule              #22, #23, "min", 0, #25
27: Toggle            false
28: Conditional       #18, #26, #27              -- age's bail chain
29: Text              "unique"
30: Text              "email"
31: Text              "email"
32: Text              "email"
33: Context_Get       #32
34: Dictionary        rule: #29, field: #30, path: #31, value: #33
35: Service_Check     "users", #34               -- validate.service, one node
36: All               #13, #28, #35              -- validate.record, no bail
```

Three things this listing fixes:

- **`validate.field` is a right-nested `Conditional` chain** ending in
  `Toggle false` — that *is* bail-per-field. A single-check field compiles
  to just the check, with no wrapper.
- **`validate.record` is `All`**, which resolves every child
  unconditionally: fields do not bail against each other, so one pass
  collects every field's first problem.
- **`validate.service` is one node per resource**, a sibling of the field
  chains rather than a member of any one field's bail chain. It therefore
  runs even when a field's pure rules already failed. Gate it if you would
  rather not pay the round trip on an already-invalid record: wrap the
  service node in `flow.conditional` on the pure-rule result. The contract
  fixes the batching, not the gating policy.

The string table is `["email", "required", "^[A-Za-z0-9._%+-]+@...$", "age",
"number", "min", "users", "field", "path", "unique", "rule", "value"]` — rule
ids, value paths, one regex and the service-check key names. No message
template, no task name, no authored document path. Authoring ergonomics cost
the serving binary zero bytes.

### 3. The finding bag for a failing write

Write `{"email": "nope", "age": 16}` against a host whose `unique` check
answers false. The run completes cleanly (`Run_Error.None`) and outputs
`false`, with three findings in this order:

| # | path | rule | parameters | produced by |
|---|------|------|------------|-------------|
| 0 | `email` | `email` | — | node 11 (`required` passed; `email` failed, and bail stops the field there) |
| 1 | `age` | `min` | `{min: 18}` | node 26 (`number` passed first) |
| 2 | `email` | `unique` | — | node 35, in the single host call |

The order is fixed: document order across fields, rule order within a field,
service findings in the order the checks were authored on the node. The same
record always produces the same bag.

### 4. The rendered sentences

```odin
sentences := make([dynamic]string)
for finding in running.findings {
    append(&sentences, messages.render(finding, options))
}
```

With `options` empty — every rule falling through to its shipped default:

```
The email must be a valid email address.
The age is invalid (min).
The email must be unique.
```

The second line is the fallback: the platform ships no default template for
`min`, because its sentence depends on what is being bounded. An application
supplies one, and optionally a label for the field:

```odin
options.labels["email"] = "email address"
options.application_overrides["min"] = {message = "You must be at least {min} to sign up."}
```

```
The email address must be a valid email address.
You must be at least 18 to sign up.
The email address must be unique.
```

A per-field override (`options.field_overrides["email/unique"]`) or a locale
catalog (`options.locale = "pt-BR"`) replaces any of these without the
program, the rules, or the findings changing at all.

## What this contract does not fix

- Where rule declarations live, and what authoring surface produces them.
- When programs are (re)compiled and when they run.
- Whether service checks are gated behind pure-rule success.
- What the host does for `unique` / `exists` / `references` — only that it
  is asked once per resource per run, and that refusing to answer fails the
  run rather than passing it.

See `docs/validation.md` for the author-facing guide and
`docs/validator-dispositions.md` for the full validator index.
