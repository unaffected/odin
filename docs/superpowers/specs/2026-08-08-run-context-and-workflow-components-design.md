# Run Context and Workflow Components — Design

Date: 2026-08-08
Status: approved pending review

## Goal

Reproduce, with the same inputs and the same output, workflows like the
GitHub event-score example from the earlier JavaScript engine: seed named
inputs, build a request URL, fetch JSON over HTTP, and reduce the response
to a number. The blueprint shape and component names need not match the
JavaScript engine — only the input/output behavior.

## What exists already

The engine is a pure expression tree. `sum` covers arithmetic; the guard
domain (`is_*`, `matches`, `contains`, `guard`, ...) covers run-time
verification. Missing: any notion of a run-scoped shared state, string
replacement, HTTP, dynamic property access, and higher-order iteration.

## 1. Context (machine package)

- New concept: `Context` — a `map[string]Value` plus the allocator its
  values are cloned into.
- `Machine` gains `context: ^Context`.
- `run_program` creates a fresh context and destroys it when the run ends.
- `run_machine` uses the context already on the machine. That is the
  middleware pipeline story: a pipeline owner creates one context, seeds it
  (for the example workflow: `url`, `username`, `scores`), runs several
  programs against it in order, and destroys it at the end.
- `context_set` clones the value into the context's allocator — resolution
  results live in `context.temp_allocator` and would not survive the run
  otherwise. `destroy_context` frees every cloned value.

### Reserved namespace

Context keys beginning with `$` belong to the machine. `context_set`
rejects them at validate time when the key is a static string, and with a
run error at resolve time when the key is computed. Machine components may
read and write `$`-prefixed keys freely.

## 2. Context components

New domain `components/context/`, four components, four new Kinds:

| Component | Inputs | Output |
|---|---|---|
| `context_get` | `key` (→String), `fallback` (→Any, optional) | `.Any` — the stored value; missing key resolves `fallback`, else null |
| `context_set` | `key` (→String), `value` (→Any) | `.Any` — the stored value, so it composes in sequences |
| `context_exists` | `key` (→String) | `.Boolean` |
| `context_type` | `key` (→String) | `.String` — one of `"missing"`, `"null"`, `"boolean"`, `"number"`, `"string"`, `"array"`, `"object"` |

## 3. Iteration through context

- `reduce` (collection domain) — inputs: `list` (→Any), `initial` (→Any),
  `callback` (Component). Output `.Any`.
- The callback is an ordinary component tree; it reads its loop state with
  `context_get`. One naming mechanism serves the whole engine.
- `$callback` is a **virtual namespace**: it is never stored in the
  context map. The machine keeps a frame stack; `reduce` pushes a frame
  `{accumulator, element, index}` before resolving the callback for each
  element and pops it in a `defer`. Frames reference the run's temporary
  values directly — no per-iteration cloning.
- `context_get` intercepts keys beginning `$callback`:
  `$callback.element` reads the top frame; each `parent` segment hops one
  frame out — `$callback.parent.element` is the enclosing loop's element.
  Reading past the outermost frame (or outside any callback) resolves the
  fallback, else null.
- Nested callbacks therefore cannot pollute or crash into each other:
  inner loops shadow by stacking, outer state stays reachable via
  `parent`, and popping via `defer` means no code path leaks a frame.
- `context_set`, `context_exists`, and `context_type` treat `$callback`
  like any reserved key: set is rejected; exists/type answer against the
  frame stack.

## 4. Composite components

A new component class, enabled by the existing compiler architecture (a
component's `compile` proc receives the Builder and may push any number of
nodes):

- **Primitive components** have a Kind, appear in the binary, and have the
  five runtime procs.
- **Composite components** have a Specification — their own name, input
  fields, validation, and error messages — but no Kind and no runtime.
  Their `compile` proc emits an expansion subtree of primitive nodes and
  returns its root. The machine, typechecker, verifier, and binary format
  never learn composites exist: sugar is free at run time.

## 5. Text and collection components

- `replace` (new domain `components/text/`, primitive) — inputs: `text`,
  `match`, `replacement` (all →String), and `all` (Boolean_Literal,
  optional, default `false`). Output `.String`. `all = false` replaces the
  first occurrence (matching JavaScript `String.replace`); `all = true`
  replaces every occurrence.
- `get` (collection domain, primitive) — inputs: `value` (→Any), `path`
  (→Any: a dot-notation string such as `"body.0.type"`, or an array of
  string/number segments for keys that contain dots), `fallback` (→Any,
  optional). Output `.Any`. Any miss along the path resolves `fallback`,
  else null. Array segments index elements; numeric path segments apply to
  arrays. Covers the `scores` lookup, reading `"type"` off each event, and
  drilling into response bodies.

## 6. HTTP domain

Requests and responses are ordinary object Values with canonical shapes —
no new Value variants:

    Request:  { "method": string, "url": string, "headers": object, "body": null|string }
    Response: { "status": number, "headers": object, "body": null|string }

Because messages are plain values, the same components serve outbound
client calls now and inbound server middleware later: a server host seeds
the context with a Request value, the program builds and returns a
Response value, and nothing new is needed.

Primitives:

- `request_send` — input: `request` (→Any, a Request value). Output
  `.Any` — a Response value. The Host does transport only:
  `request: proc(user: rawptr, method: string, url: string, headers: map[string]string, body: string) -> (status: int, headers: map[string]string, body: string, ok: bool)`,
  results allocated in `context.temp_allocator`. `ok = false` (transport
  failure) is a run error. A non-2xx status is NOT an error — the author
  guards `get(response, "status")`. The response body stays a raw string —
  authors parse it explicitly with `json_parse`. `default_host` leaves the
  proc nil (Odin core has no TLS), so programs using it without a capable
  host fail cleanly; the CLI supplies a curl-backed host.
- `header_get` — inputs: `message` (→Any, Request or Response), `name`
  (→String), `fallback` (→Any, optional). Output `.Any`. Header names are
  case-insensitive — the reason this is not plain `get`.
- `header_set` — inputs: `message`, `name`, `value` (→String). Output
  `.Any` — a new message value with the header set, names normalized.
  Functional update; works on requests and responses alike.

Composites (compile to primitives and literals):

- `request_create(method: Choice, url: →String, headers?: →Object,
  body?: →String)` → expands to `object` nodes producing a Request value.
- `request_get(url, headers?)` → `request_send(request_create(GET, ...))`.
- `request_post(url, body, headers?)` — likewise `request_put`,
  `request_patch`, `request_delete`.

The request body is always a string at send time: authors encode with
`json_print` and set content types with `header_set`. No hidden
serialization.

## 7. Codec domain

Parsing is not an HTTP feature — webhook payloads, files, and scraped
pages need the same components. New domain `components/codec/`,
primitives:

- `json_parse` — inputs: `text` (→String), `fallback` (→Any, optional).
  Output `.Any`. Unparseable text resolves `fallback`, else run error.
- `json_print` — input: `value` (→Any). Output `.String`.
- Phase 2: `html_parse(text)` → element values shaped
  `{ "tag": string, "attributes": object, "children": array of element|string }`,
  and `select(document, selector)` for CSS-selector queries. Shape fixed
  now so nothing moves later. `url_encode(text)` joins them for query
  strings.

## 8. Typing

`context_get`, `get`, `header_get`, `header_set`, `json_parse`,
`request_send`, and `reduce` output `.Any`. Context is deliberately dynamic — authors calling
third parties receive data no load-time check can see. The guard domain
plus `context_exists` and `context_type` carry run-time safety.

For `.Any` values to be usable at all, `.Any` becomes **bidirectionally
assignable**: an `.Any` actual satisfies any expectation (author-time
`assignable` and the load-time typecheck helpers both accept it), and the
existing run-time operand checks (`resolve_number_operand` and friends
returning `.Type_Mismatch`) enforce the contract when the value actually
arrives. Without this, `sum(context_get(...), ...)` cannot type — which
would make dynamic context useless.

## 9. Program and binary format

Twelve new primitive Kinds: `Context_Get`, `Context_Set`,
`Context_Exists`, `Context_Type`, `Reduce`, `Replace`, `Get`,
`Request_Send`, `Header_Get`, `Header_Set`, `Json_Parse`, `Json_Print`.
Composites emit no Kinds. All fit the existing `a/b/c` node scheme:

| Kind | a | b | c | value |
|---|---|---|---|---|
| Context_Get | key node | fallback node or NIL_INDEX | — | — |
| Context_Set | key node | value node | — | — |
| Context_Exists | key node | — | — | — |
| Context_Type | key node | — | — | — |
| Reduce | list node | initial node | callback node | — |
| Replace | text node | match node | replacement node | `all` as 0/1 |
| Get | value node | path node | fallback node or NIL_INDEX | — |
| Request_Send | request node | — | — | — |
| Header_Get | message node | name node | fallback node or NIL_INDEX | — |
| Header_Set | message node | name node | value node | — |
| Json_Parse | text node | fallback node or NIL_INDEX | — | — |
| Json_Print | value node | — | — | — |

The `.rp` format version bumps.

## 10. Collapse: pre-calculating pure branches

A new compiler pass between emit and encode, and part of the reason the
binary format exists: pure branches collapse into literal values at
compile time, so the machine never re-computes what never changes.

- Every primitive Kind gains a purity flag, registered in the catalog
  alongside the runtime procs. Pure: the literals, arithmetic, the guard
  checks, logic, `length`, `replace`, `get`, `header_get`, `header_set`,
  `json_parse`, `json_print`. Impure: `log`, `random`, `request_send`,
  the `context_*` family, and (for now) `reduce`.
- The pass walks the node table forward — postorder guarantees children
  are visited first. A node whose Kind is pure and whose children have all
  collapsed to literals is evaluated by calling its own resolve proc (nil
  host, empty context — a pure component touches neither), and the node is
  rewritten as the literal encoding of its value. Array and object values
  encode as literal nodes with folded children.
- Encode then emits only nodes reachable from the root, renumbering —
  collapsed subtrees vanish from the binary.
- A `guard` whose condition collapses to `false` is a **compile-time
  error**: a branch that deterministically fails should never ship.
  Likewise `quotient` by a folded zero, and any other deterministic run
  error surfaced during folding.
- `sequence` and `conditional` fold structurally: a `conditional` whose
  condition collapses picks its branch at compile time; a `sequence` of
  collapsed steps collapses to its last value.
- Composites get this for free — they expand to primitives before the
  pass runs. `request_create` with static method and url collapses to a
  single object literal.
- Later (out of scope now): folding `reduce` when its callback provably
  reads only `$callback.*` context keys — statically detectable since
  `context_get` keys are usually literal strings.

## 11. Error handling

- `context_set` on a `$`-prefixed computed key: run error.
- `reduce` on a non-array list value: run error (typecheck cannot catch it
  since the list is `.Any`).
- `get` on a value that lacks the path (wrong shape or missing key):
  resolves fallback, else null — misses are data, guards verify.
- `header_get`/`header_set` on a value that is not an object: run error.
- `request_send` on a value that is not Request-shaped, with `ok = false`,
  or with a nil host proc: run error.
- `json_parse` on unparseable text: fallback, else run error.

## 12. Tests and example

- Unit tests per primitive component; `request_send` tested against a mock
  host. Composite tests assert the compiled expansion — that
  `request_get` emits exactly the `request_send`+`object` subtree — and
  their validation messages.
- End-to-end test reproducing the GitHub workflow: a blueprint that seeds
  `scores`, `username`, and `url` via `context_set`, then
  replace → request_get → json_parse(get(response, "body")) → reduce, run
  against a mock host returning fixture events JSON, asserting the exact
  final score.
- New example pair `examples/github-score.json` / `.rp`.
- Collapse tests: pure expressions collapse to single literals; impure
  nodes and their ancestors survive; a deterministically failing `guard`
  and a folded division by zero are compile errors; collapsed binaries
  contain no unreachable nodes and still resolve to identical values.

## Out of scope

- `map`/`filter` iteration components (reduce establishes the mechanism;
  they follow the same pattern later).
- Phase 2 codecs: `html_parse`, `select`, `url_encode` (shapes fixed in
  section 7).
- Named-result syntax sugar (`output:` bindings) — nesting plus
  `context_set` covers it.
- Cross-program pipeline contract checking (context is dynamic by design).
- Inbound server hosting (the value-based message model already supports
  it; a server host seeding `request` into context is its own project).
