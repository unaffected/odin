# Tasks, Verification, and Validation Platform — Feature Plan (WHAT, not HOW)

> One-shot scope: this plan is the complete A→B for the round. No phased
> follow-ups, no deferred tails. Sequencing dependency: the schema/engine
> rename + binary format v4 initiative
> (`docs/superpowers/specs/2026-08-08-schema-engine-rename-and-format-v4-design.md`)
> lands first; this plan is written in that vocabulary and extends it.

## Context

The engine compiles authored JSON into verified binary programs. This round
turns the component catalog into a composable **task** system and gives the
platform production-grade **verification** (opt-in trust-boundary checks) and
**validation** (message-bag findings at full Respect\Validation breadth,
including service-backed checks: database exists/unique/references). Standing
constraints for every section: wide authoring surface, narrow runtime kernel;
authoring ergonomics must cost the serving binary zero bytes and zero branches;
no new runtime Kind unless a check is genuinely irreducible.

---

## A. Tasks — vocabulary and catalog organization

- "Component" is renamed **task** everywhere: types, procs, file/package names,
  docs, and the JSON-facing names in authored schemas.
- Task ids are dot-namespaced (`number.is_number`, `guard.equal`,
  `request.send`) — the same naming shape the wider platform uses.
- The catalog is organized by **module** with one placement rule: a task lives
  in the module of the type/domain of its primary operand. Module set fixed in
  this round: `value`, `number`, `text`, `list`, `dictionary`, `guard`,
  `logic`, `flow`, `context`, `request`, `codec`, `effect`, `validate`.
- A task may appear in additional modules **only** as a declared alias (B).
  Aliases share one implementation; duplicates are deliberate, never drift.

**Done when:** every task has a dotted id and exactly one canonical home;
the catalog listing reads as an organized product surface; no orphan or
ambiguous placements remain.

## B. Partial-application aliases

- A task can be declared as **another task with inputs pre-bound**
  (`number.is_number` = `value.is_type` with `type: "number"`). Declaration is
  one registration entry — data, never a hand-written compile proc.
- The alias's specification (name, description, narrowed input schema, output
  type) is **derived** from the target plus bindings. Narrowed schemas give the
  UI builder simpler forms automatically.
- Hard rule: an alias may **bind and narrow, never modify**. Divergent behavior
  requires promotion to a standalone task.
- Compilation erases aliases completely: expansion → collapse folds bound
  literals → encode. Compiled output of any alias chain is byte-identical to
  the equivalent hand-written primitive program.

**Done when:** adding an alias is one declaration; a three-hop alias chain
encodes byte-identical to its direct primitive equivalent (golden test).

## C. Provenance

- Authoring mode records, per emitted node, the **originating task id and
  authored document path** — the name the author actually used, pre-expansion.
- Every run error, verification failure, and validation finding reports through
  provenance: authors see `number.is_number` at their document path, never the
  expanded internals.
- Provenance is a side artifact of the authoring build: present in
  authoring/debug output, **absent from serving binaries** — zero size or
  speed cost at run time.

**Done when:** a run error raised inside an alias/composite expansion names the
authored task and path; serving binaries carry zero provenance bytes.

## D. `verify` — opt-in verification of untrusted outputs

- New task `verify(value, schema)`: resolves to `value` on match; on mismatch
  produces a run error carrying structured findings (per E) with exact paths
  into the value.
- Schemas are ordinary dictionary **values**, same MCP-style shape as task
  output schemas. Static schemas fold under collapse and are compiled at author
  time into a pre-flattened check — no per-run schema interpretation. Dynamic
  schemas (from context, from resource definitions) are supported and
  interpreted at run time; both paths produce identical findings.
- **Type refinement:** with a static schema, `verify` outputs the schema's
  structural type, not `.Any`. Downstream of a verified impure call, static
  typing and UI-builder autocomplete return.
- Injection policy lives in the authoring layer, not the engine: the config
  builder proxies a task's declared output schema through as the `verify`
  schema automatically at impure boundaries (default-on, author-removable).
  The engine sees only an ordinary node.

**Done when:** verified impure calls type as their schema downstream; mismatch
findings carry value-paths; unwrapped impure calls behave exactly as today;
static-schema verification performs no schema interpretation at run time.

## E. Validation findings — the message bag

- One result shape platform-wide: a **bag of structured findings**
  `{path, rule, parameters}`. Producers: author-time schema validation (the
  existing Report converges on this shape), runtime record validation,
  `verify` mismatches, migration impact errors.
- **Findings and rendering are separate layers.** Templates interpolate
  parameters (`"The {field} must be at least {min} characters"`). Resolution
  order: field-level override → application-level override → locale catalog →
  rule default. Every rule ships a well-written default message **and** a
  negated-form message (for `not`-wrapped rules). Rendering is locale-aware:
  message catalogs are keyed by rule id + locale; findings themselves are
  locale-free data.
- **Field labels** are distinct from paths: templates render "delivery
  address", not `shipping.address_line_1`. Labels live on field definitions
  and flow into rendering.
- Bag semantics: collect-all across fields; **bail-per-field** (a `required`
  failure suppresses that field's remaining checks — one finding per field per
  underlying cause); nested paths with indexes (`items.2.quantity`); findings
  are ordered deterministically (document order, then rule order).
- Conditional rules (`required_if`, sibling-dependent rules) compose from
  existing guard/flow tasks — no separate rule engine, no special syntax.

**Done when:** identical finding shapes flow from author-time validation,
runtime validation, and `verify`; one template layer renders with the full
resolution order including locale; the UI builder binds findings to inputs by
path; bail-per-field and deterministic ordering hold under test.

## F. Validator catalog — full Respect\Validation breadth, in this round

- **Kernel primitives** — the only new engine surface. Complete set:
  - `text.matches` (regex; exists), `text.length`, `text.starts_with`,
    `text.ends_with`, `text.casing` (upper/lower/title), `text.charset`
    (alpha, alphanumeric, digit, hex, base64, punctuation, whitespace,
    printable, vowel/consonant classes — parameterized, one primitive),
    `text.trimmed`
  - `number.compare` (exists via guards), `number.parity`,
    `number.multiple_of`, `number.sign`, `number.finite`
  - `value.is_type` (exists), `value.equal`/`identical` (exist),
    `value.in_set`, `value.empty`/`not_empty`
  - `date.parse`, `date.compare`, `date.component` (weekday, leap-year,
    age-from-birthdate derive from these)
  - `checksum` — parameterized algorithm task: Luhn, mod-11, mod-97, verhoeff.
  - `list.map`, `list.filter`, `list.each` — required for element-wise
    validation (`reduce` exists; these complete the iteration family and are
    in scope now, not later)
  - `list.sorted`, `list.unique`, `list.contains_all`/`contains_any`
- **Breadth via aliases and composites over the kernel** — shipped complete in
  this round, organized by module. Representative (not exhaustive) mapping:
  email, url, domain, tld, ip (v4/v6/CIDR), mac_address, uuid, slug, json,
  semantic version, hex color, country/currency/language/subdivision codes,
  postal codes (parameterized by country), phone, credit_card (+ brand),
  iban, isbn, imei, and the national document numbers (cpf, cnpj, bsn, nif,
  nip, pesel, …) as checksum/regex compositions.
- **Coverage disposition table — the completeness guarantee.** Every validator
  on the Respect\Validation validators index receives exactly one disposition
  in a checked-in table: `kernel primitive` | `alias` | `composite` |
  `host-backed` | `rejected (with stated reason)`. Legitimate rejections exist
  (e.g. PHP-runtime introspection like `instance`, `callableType`; filesystem
  checks like `symbolicLink` are host-backed or rejected) — but every rejection
  is explicit and reasoned. No validator is silently skipped.
- **The `rule` bridge**: one composite binding predicate + rule id +
  parameters + path → appends a structured finding (E) on failure. Every
  guard, catalog validator, and user-composed predicate becomes a message-bag
  validator through this single mechanism. Combinators are the existing
  catalog: `logic.all/some/none`, `flow.conditional`, `dictionary.get` +
  paths, `list.each` for element-wise application, plus a `not` wrapper that
  selects negated messages.
- Every catalog validator ships with: derived/authored spec, default +
  negated message templates, and tests (valid inputs, invalid inputs,
  finding parameters).

**Done when:** the disposition table covers 100% of the Respect index with no
blank cells; every non-rejected validator is implemented, documented, and
tested in this round; no new Kind exists beyond the kernel list above.

## G. Service-backed validators

- `exists`, `unique`, `references`, `dns_resolves`, `reachable` are **impure,
  host-backed** validator tasks producing the same finding shape. All are
  defined and shipped in this round — none deferred.
- **Batching is a requirement, not an optimization:** all service checks in a
  validation program against the same target resolve through one host call per
  target. The purity model already excludes them from collapse.
- The host contract (proc signatures, batch shapes, error semantics) is fully
  specified here; storage/network specifics stay behind the Host boundary.
  Hosts that lack a capability fail closed with a clear run error, exactly like
  `request.send` on a nil transport today.

**Done when:** a validation program with N service rules over one resource
issues one host call for them (asserted under test); failures land in the bag
with path + parameters; a capability-less host fails closed.

## H. Rules on resources — the integration contract

- Field/resource definitions (owned by the resource/record/field initiative)
  attach validation rules as authored data; rules **compile to one validation
  program per resource**, run before writes.
- Contract fixed by this plan: rules are ordinary task compositions; results
  are finding bags; service checks batch per G; messages render per E.
  The data-platform plan owns where rules are declared and when programs run —
  nothing in this round blocks on it, and nothing in it changes this contract.

---

## Sequencing (one continuous round)

A (rename + modules) → B + C together (aliases require provenance to be
debuggable) → E (finding shape) → D (`verify` emits findings) → F (kernel,
then full catalog + disposition table) → G (service-backed) → H contract
documented. The round is complete only when every "Done when" above holds —
there is no partial-ship point.

## Round verification

- All suites green through A–C (reorganization + erasure are behavior-neutral).
- Golden compile tests: alias/composite programs encode byte-identical to
  hand-written primitive equivalents; serving binaries contain no provenance.
- Catalog conformance: disposition table 100% covered; per-validator test
  fixtures (valid/invalid/parameters) pass for every implemented validator.
- End-to-end validation program: pure rules + checksum validator + conditional
  rule + `list.each` element rules + batched `unique` — asserting the exact
  finding bag, deterministic ordering, bail-per-field, and rendered messages
  through the full override/locale resolution order.
- `verify` end-to-end: mock host returns wrong-shaped data → findings with
  authored-path provenance; downstream typing rejects at author time when the
  static schema changes.
- Performance assertions: static-schema verification and compiled validation
  programs perform zero schema/rule interpretation at run time; serving binary
  size for an aliased catalog program equals the primitive-equivalent size.
