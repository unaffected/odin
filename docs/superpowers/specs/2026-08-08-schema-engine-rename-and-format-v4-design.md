# Schema/Engine rename and binary format v4

Date: 2026-08-08
Status: approved

Two sub-projects, done in order: (1) a naming sweep across the codebase,
(2) a redesigned binary program format. Renames land first so the format
work is written once in the new vocabulary.

## Goals

- Rename to the platform vocabulary: schema, engine, and the value type
  names (text, toggle, list, dictionary, number, null).
- Keep Odin conventions everywhere — Ada_Case types, snake_case procs —
  so odinfmt works untouched.
- Rebuild the binary format as a zero-copy, sectioned program AST that
  can live in Redis and load into a serving process with no per-node
  decode and no string cloning.
- Two platform modes shape the trade-offs: **authoring** (validate,
  compile, collapse, encode — correctness over speed) and
  **executing/serving** (load pre-compiled programs fast, run them
  safely).

## Non-goals

- No v3 migration path. Format v3 dies; the `examples/*.rp` binaries are
  re-encoded from their JSON documents.
- No content hashing, section registry, or stored type annotations (the
  "full IR" option) — deferred until a real need appears.
- No blanket shortening of every proc name. Only the renames listed
  below; everything else keeps its current name.

## Part 1 — rename sweep

Pure mechanical; the test suites must pass unchanged after this phase.

### Packages

| now | new |
|---|---|
| `blueprint` | `schema` |
| `machine` | `engine` |
| `compiler`, `components`, `cli` | unchanged |

### Types and procs

| now | new |
|---|---|
| `Machine` | `Engine` |
| `blueprint.Specification` | `schema.Schema` |
| `specification_for` | `find` (called as `schema.find`) |
| `Component_Runtime` | `Runtime` |
| `emit_field`, `emit_optional_field`, `emit_list_field`, `emit_map_field` | `field`, `optional_field`, `list_field`, `map_field` |

Explicitly **unchanged**: `validate`, `collapse`, `resolve`, `typecheck`,
`verify`, `encode`, `load`, `destroy`, `Load_Error` and its variants,
the `report_*` message helpers, `Program`, `Host`, `Value`, `Node`,
`Builder`, `Report`.

### Value type vocabulary

Applied everywhere the old words appear: `Kind` variants, `Type`,
`Value`, predicates, message helpers, file names, and the JSON-facing
component names in authored schemas.

| now | new |
|---|---|
| `String` / `"string"` | `Text` / `"text"` |
| `Boolean` / `"boolean"` | `Toggle` / `"toggle"` |
| `Array` / `"array"` | `List` / `"list"` |
| `Object` / `"object"` | `Dictionary` / `"dictionary"` |
| `Number`, `Null` | unchanged |
| `Is_String`, `Is_Boolean`, `Is_Array`, `Is_Object` | `Is_Text`, `Is_Toggle`, `Is_List`, `Is_Dictionary` |
| `report_field_not_string` etc. | `report_field_not_text` etc. |

The component domain `components/literal/` becomes `components/value/`:
`text.odin`, `toggle.odin`, `list.odin`, `dictionary.odin`,
`number.odin`, `null.odin`, `noop.odin`.

The `examples/*.json` documents are updated to the new component names
and re-encoded. Internal plumbing names that merely mention a host-language
type (the program string table, `strings:` field, `core:strings` usage)
are not value types and keep their names.

### Test consolidation

All tests move to the `tests/` directory as `package tests`. The
`compiler/*_test.odin` files currently sit inside `package compiler`;
after the move they exercise the public API only — any package-private
symbol a test still needs gets exported (or the test rewritten against
the public surface) rather than the test staying in-package.

## Part 2 — binary format v4 (sectioned pools)

### Layout

All integers little-endian. Sections appear in order; the consts section
is padded to 8-byte alignment.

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

- Nodes shrink 21 B → 8 B and gain unlimited operands via
  `first`/`count` into the operand pool. The a/b/c squeeze is gone;
  numbers move to the const pool, booleans and small integers ride as
  immediates.
- Tagged operands replace `Reference_Layout` entirely. Collapse,
  printers, and future passes walk any program generically — no
  per-kind layout tables.
- 30-bit payloads cap a program at ~1 B nodes / strings / consts.
- Programs remain flat postorder: every node-ref operand points strictly
  below its parent, so cycles are impossible and one forward pass
  verifies the whole program.

### Loading (serving mode)

`load` performs, in order:

1. Header check: magic, version, and the section sizes must sum exactly
   to the buffer length.
2. One O(n) structural pass: every kind is known; every node's
   `first + count` lies inside the operand pool; every operand tag is
   valid for its position with its index in range; node refs are
   strictly less than the referencing node's index; string spans lie
   inside the blob.
3. `typecheck` — O(n), allocation-free, kept even for pre-verified
   programs so corrupt Redis bytes fail closed.
4. Slice construction: `nodes`, `operands`, `consts` are casts into the
   buffer; `strings` is one small allocation of slices into the blob.

On any failure the returned program is empty and nothing leaks. The
buffer must be 8-byte aligned; `load` copies into an aligned allocation
when handed an unaligned buffer (still at most one copy total).

### In-memory model

```odin
Program :: struct {
    bytes:    []byte,    // owned, 8-aligned backing buffer
    root:     u32,
    nodes:    []Node,    // cast into bytes
    operands: []u32,     // cast into bytes
    consts:   []f64,     // cast into bytes
    strings:  []string,  // one allocation; each entry slices the blob
}

Node :: struct { kind: Kind, flags: u8, count: u16, first: u32 }  // 8 B
```

`destroy` frees `strings` and `bytes` — nothing else. `Builder` grows
the four pools and interns consts and strings for deduplication;
`encode` writes the sections with padding. Encode refuses to emit a
structurally or type-invalid program (authoring-side guarantee).

### Downstream changes

`Builder`, `collapse`, `typecheck`, `resolve`, and every component's
compile/typecheck/resolve procs move from a/b/c slots to the operand
model. `Reference_Layout` and its registration table are deleted.

## Sequencing

1. **Rename sweep** — packages, types, procs, value vocabulary, file
   moves, examples JSON, and test consolidation into `tests/`. Tests
   pass unchanged (modulo renamed identifiers in the tests themselves).
2. **Format v4** — new `Node`/`Program`, operand pool, encode/load,
   downstream pass updates, re-encode `examples/*.rp`.

## Testing

- Existing suites carry over renamed and must stay green after part 1.
- Round-trip: build → encode → load → structural equality, for every
  example and a synthetic program exercising every `Kind`.
- Corrupt-input table, each failing closed with no leak: bad magic,
  wrong version, size mismatch, truncated section, out-of-range operand
  index, invalid tag, forward node ref, string span overflow, trailing
  bytes.
- Alignment: loading from an intentionally misaligned buffer takes the
  copy path and succeeds.
- End-to-end: `github-score`, `health-check`, and the other examples run
  from freshly encoded v4 binaries through the CLI host.
