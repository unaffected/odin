# Validator disposition table

Every validator on the [Respect\Validation](https://respect-validation.readthedocs.io/) validators
index, matched against the shipped catalog, with exactly one disposition each:

- **kernel primitive** — a real engine `Kind`, resolved and run directly.
- **alias** — a partial application of another task (`schema.Alias`); erased at compile time.
- **composite** — a `Schema` with `id = .Invalid`; its `compile` emits an expansion of
  primitives, so it never exists at run time either, but it is not a simple field-binding
  alias (it composes two or more tasks, or adds shape the target alone can't express).
- **composite (recipe documented; not shipped as a named task)** — the platform expresses the
  validator, but by composing shipped tasks in the author's own document, not through a task
  of its own. The third column records the recipe. Nothing to resolve in the catalog: there
  is no entry with this name, and that is the point of saying so here.
- **host-backed** — served by a Host effect proc (impure), not a pure kernel/alias/composite.
  See the note at the end of this file for the shipped host-backed surface.
- **rejected (reason)** — out of scope for the platform, with the reason recorded inline.

Every disposition word in the table is checked against the live catalog by
`tests/disposition_test.odin`: kernel-primitive rows must name a `schema.find` hit whose id is
not `.Invalid`, composite rows a `schema.find` hit whose id IS `.Invalid`, alias rows a
`schema.find_alias` hit, and host-backed rows a real task. Recipe rows are the one kind that
skips resolution, because saying "not shipped as a named task" is the claim being made.

Filesystem-facing validators (`directory`, `exists(file)`, `file`, `executable`, `readable`,
`writable`, `symbolicLink`, `uploaded`, `image`, `mimetype`, `extension`, `size(file)`) and
PHP-runtime-introspection validators are each given their own row below rather than grouped,
so the "every validator gets exactly one disposition" guarantee holds per validator, not per
group.

| Respect validator | Disposition | Task id / reason |
|---|---|---|
| allOf | kernel primitive | `logic.all` |
| alnum | alias | `text.alphanumeric` |
| alpha | alias | `text.alpha` |
| alwaysInvalid | composite (recipe documented; not shipped as a named task) | `value.toggle(false)` under `validate.rule` |
| alwaysValid | composite (recipe documented; not shipped as a named task) | `value.toggle(true)` |
| anyOf | kernel primitive | `logic.some` |
| arrayType | alias | `list.is_list` |
| arrayVal | alias | `list.is_list` |
| attribute | rejected | PHP object/attribute introspection; no counterpart in compiled programs (see `property` row) |
| base | rejected | arbitrary-radix conversion is not a validation the platform serves; `text.checksum`/`text.matches` cover the shipped needs |
| base64 | alias | `text.base64` |
| between | kernel primitive | `guard.between_or_equal` |
| bic | alias | `text.bic` |
| boolType | alias | `value.is_toggle` |
| boolVal | alias | `value.is_toggle` |
| bsn | composite | `text.bsn` |
| callableType | rejected | PHP-runtime introspection; no counterpart in compiled programs |
| callback | rejected | arbitrary host-language callbacks would breach the safety model; `validate.rule` over authored predicates is the platform's answer |
| charset | kernel primitive | `text.charset` |
| cnh | rejected | Brazilian driver-license checksum; out of shipped national-id scope — add as a `text.checksum` choice if demanded |
| cnpj | composite | `text.cnpj` |
| consonant | alias | `text.consonant` |
| contains | kernel primitive | `text.contains` (text) / `value.in_set` (lists) |
| containsAny | kernel primitive | `list.contains_any` |
| control | alias | `text.control` |
| countryCode | composite | `text.country_code` |
| cpf | composite | `text.cpf` |
| creditCard | composite | `text.credit_card` |
| currencyCode | composite | `text.currency_code` |
| date | composite (recipe documented; not shipped as a named task) | `text.parse_date` + `validate.rule` |
| dateTime | kernel primitive | `text.parse_date` |
| decimal | composite (recipe documented; not shipped as a named task) | `logic.not(number.integer(v))` over `number.is_number` |
| digit | alias | `text.digit` |
| directory | rejected | filesystem checks live behind the Host boundary; none are part of the serving platform's validation surface |
| exists (file) | host-backed | `validate.service` with the rule string `exists` — filesystem existence itself is rejected (Host boundary), but the record sense of "exists" (does a key exist in a host-backed store) is what the batched service check answers |
| executable | rejected | filesystem checks live behind the Host boundary |
| extension | rejected | filesystem checks live behind the Host boundary |
| file | rejected | filesystem checks live behind the Host boundary |
| image | rejected | filesystem/mimetype introspection lives behind the Host boundary |
| mimetype | rejected | filesystem checks live behind the Host boundary |
| readable | rejected | filesystem checks live behind the Host boundary |
| size (file) | rejected | filesystem checks live behind the Host boundary |
| symbolicLink | rejected | filesystem checks live behind the Host boundary |
| uploaded | rejected | filesystem checks live behind the Host boundary; upload handling is a Host concern |
| writable | rejected | filesystem checks live behind the Host boundary |
| domain | composite | `text.domain` |
| each | kernel primitive | `list.each` |
| email | alias | `text.email` |
| endsWith | kernel primitive | `text.ends_with` |
| equals | kernel primitive | `guard.equal` |
| equivalent | rejected | loose PHP `==` semantics have no counterpart in the value model; `guard.equal` is exact |
| even | alias | `number.even` |
| factor | composite (recipe documented; not shipped as a named task) | `number.multiple_of(candidate, v)` with roles swapped — record recipe |
| falseVal | composite (recipe documented; not shipped as a named task) | `guard.equal(v, value.toggle(false))` |
| fibonacci | rejected | novelty predicate with no product demand; recipe (reduce-based) documented here if ever wanted |
| filterVar | rejected | PHP `filter_var` passthrough; no counterpart in compiled programs |
| finite | kernel primitive | `number.finite` |
| floatType | alias | `number.is_number` |
| floatVal | alias | `number.is_number` |
| graph | alias | `text.graphical` |
| greaterThan | kernel primitive | `guard.greater` |
| hetu | rejected | national documents beyond the shipped set (cpf, cnpj, bsn, nif, nip, pesel); one `text.checksum` choice + alias away when demanded |
| hexRgbColor | alias | `text.hex_color` |
| iban | composite | `text.iban` |
| identical | kernel primitive | `guard.equal` (values have no identity distinct from equality) |
| imei | composite | `text.imei` |
| in | kernel primitive | `value.in_set` |
| infinite | composite (recipe documented; not shipped as a named task) | `logic.not(number.finite(v))` |
| instance | rejected | PHP-runtime introspection |
| intType | kernel primitive | `number.integer` |
| intVal | kernel primitive | `number.integer` |
| ip | composite | `text.ip` (v4/v6/any); CIDR via alias `text.ip_cidr` |
| isbn | composite | `text.isbn` |
| iterableType | alias | `list.is_list` |
| json | composite | `text.json` |
| key | composite (recipe documented; not shipped as a named task) | `dictionary.get` + rule |
| keyExists | composite (recipe documented; not shipped as a named task) | `value.verify` over a static required-property schema — recipe |
| keySet | composite (recipe documented; not shipped as a named task) | `value.verify` with a static schema |
| keyValue | composite (recipe documented; not shipped as a named task) | `value.verify` with a static schema |
| languageCode | composite | `text.language_code` |
| leapDate | composite (recipe documented; not shipped as a named task) | `text.parse_date` + `number.leap_year` |
| leapYear | composite | `number.leap_year` |
| length | composite (recipe documented; not shipped as a named task) | `value.length` + `guard.between_or_equal` |
| lessThan | kernel primitive | `guard.less` |
| lowercase | alias | `text.lowercase` |
| luhn | kernel primitive | `text.checksum("luhn")` |
| macAddress | alias | `text.mac_address` |
| max | kernel primitive | `guard.less_or_equal` |
| maxAge | composite (recipe documented; not shipped as a named task) | `text.parse_date` + timestamp arithmetic against a context-supplied `now` (the engine has no clock; hosts seed `now` into context) — record the recipe |
| minAge | composite (recipe documented; not shipped as a named task) | `text.parse_date` + timestamp arithmetic against a context-supplied `now` — same recipe as `maxAge` |
| min | kernel primitive | `guard.greater_or_equal` |
| multiple | kernel primitive | `number.multiple_of` |
| negative | kernel primitive | `number.negative` |
| nfeAccessKey | rejected | national documents beyond the shipped set; one `text.checksum` choice + alias away when demanded |
| nif | composite | `text.nif` |
| nip | composite | `text.nip` |
| no | alias | `text.no` |
| noWhitespace | composite (recipe documented; not shipped as a named task) | `logic.not(text.matches(v, "[ \t\r\n]"))` (unanchored) |
| noneOf | kernel primitive | `logic.none` |
| not | composite | `logic.not`; `validate.rule`'s `negated` flag carries the same sense on a rule |
| notBlank | composite | `text.not_blank` |
| notEmoji | rejected | requires Unicode emoji property tables; out of scope with reason recorded |
| notEmpty | composite | `value.not_empty` |
| notOptional | composite | `value.not_empty` (the platform has no optional wrapper) |
| nullType | alias | `value.is_null` |
| number | alias | `number.is_number` |
| numericVal | alias | `number.is_number`; the text-parses-as-number case is an authored `logic.some` over it, not a shipped task |
| objectType | alias | `dictionary.is_dictionary` |
| odd | composite | `number.odd` |
| oneOf | kernel primitive | `logic.some` |
| optional | rejected | PHP null/absent wrapper; the platform expresses optionality in `required` lists |
| perfectSquare | rejected | novelty numeric predicate, no demand |
| pesel | composite | `text.pesel` |
| phone | alias | `text.phone` |
| phpLabel | rejected | PHP identifier rules; no counterpart in compiled programs |
| pis | rejected | national document beyond the shipped set (see `hetu` row for the recipe) |
| polishIdCard | rejected | national documents beyond the shipped set; one `text.checksum` choice + alias away when demanded |
| portuguesePis | rejected | national documents beyond the shipped set; one `text.checksum` choice + alias away when demanded |
| positive | kernel primitive | `number.positive` |
| postalCode | composite | `text.postal_code` |
| primeNumber | rejected | novelty numeric predicate, no demand |
| printable | alias | `text.printable` |
| property | rejected | PHP object introspection; no counterpart in compiled programs |
| punct | alias | `text.punctuation` |
| regex | kernel primitive | `text.matches` |
| resourceType | rejected | PHP resource introspection |
| roman | alias | `text.roman_numeral` |
| scalarVal | composite (recipe documented; not shipped as a named task) | `logic.some(value.is_toggle(v), number.is_number(v), text.is_text(v))` |
| size | rejected | filesystem checks live behind the Host boundary (see `size (file)` row) |
| slug | alias | `text.slug` |
| sorted | kernel primitive | `list.sorted` |
| space | alias | `text.whitespace` |
| startsWith | kernel primitive | `text.starts_with` |
| stringType | alias | `text.is_text` |
| stringVal | alias | `text.is_text` |
| subdivisionCode | alias | `text.subdivision_code` |
| subset | kernel primitive | `list.contains_all` (superset roles documented) |
| time | alias | `text.time` |
| tld | alias | `text.tld` |
| trueVal | composite (recipe documented; not shipped as a named task) | `guard.equal(v, value.toggle(true))` |
| type | kernel primitive | `value.is_type` |
| unique | kernel primitive | `list.unique` |
| uppercase | alias | `text.uppercase` |
| url | alias | `text.url` |
| uuid | alias | `text.uuid` |
| version | alias | `text.semantic_version` |
| videoUrl | rejected | provider-specific URL heuristics; `text.url` + author regex covers it |
| vowel | alias | `text.vowel` |
| when | kernel primitive | `flow.conditional` (`required_if`-style conditional rules compose from guard/flow) |
| yes | alias | `text.yes` |

## Filesystem group, deduplicated

The filesystem-facing validator names (`directory` through `writable`, in the alphabetical
run near the top of the table) are each listed exactly once, at their own alphabetical
position — there is no separate "filesystem group" row and no second mention later in the
table. `size (file)` (the filesystem check) and `size` (the later, distinct validator name
referencing it in its reason text) are two different first-column values, not a repeat of
the same name. No validator name repeats.

## Host-backed validators

Exactly one row above carries the `host-backed` disposition: `exists (file)`. Respect's
`Exists` validator checks filesystem existence (rejected — Host boundary, no counterpart),
but the same *name* covers a second, more useful sense in a served platform: does a key exist
in a host-backed record store (a database row, a remote resource). That sense is shipped, and
this is the whole host-backed surface it belongs to:

- `validate.service` — one batch of record-service checks against one resource. The rule is a
  **string inside the check dictionary** (`exists`, `unique`, `references`), not a task name;
  every such rule for a resource compiles into ONE node and ONE `host.service` call.
- `validate.dns_resolves` — does this domain resolve in DNS. Its own task, one
  `host.dns_resolve` call.
- `validate.reachable` — is this URL reachable. Its own task, one `host.reachable` call.

There is no `validate.exists`, `validate.unique`, or `validate.references` task and there is
not meant to be: three separate tasks would mean three storage round trips where the batched
node makes one. `exists`, `unique`, and `references` are rule strings carried by
`validate.service`'s check dictionaries, and they are also the finding rule ids the bag
reports and the keys `messages/catalog.odin` renders. See
`docs/resource-rules-contract.md` for the full contract, including the three fail-closed
branches.

All three tasks resolve in the live catalog, so `tests/disposition_test.odin` resolves
host-backed rows like any other — it no longer skips them.
