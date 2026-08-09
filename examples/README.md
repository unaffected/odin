# Examples

Every example ships as the authored JSON document and its compiled `.rp`
program. Run either form:

```sh
./bin/ruthless run examples/basics/fizzbuzz.rp
./bin/ruthless run examples/basics/fizzbuzz.json    # compiles in memory
```

## basics/ — pure computation

| Example | Shows |
|---------|-------|
| `threshold` | Arithmetic, guards, and logic composed into a conditional. |
| `fizzbuzz` | Conditionals over `number.multiple_of`. The `.zip` files beside it are the size demonstration: the 164-byte binary beats even the *zipped* 1,033-byte JSON (370 bytes). |
| `damage` | An RPG damage roll: `effect.random` and `effect.log` through the App. |

## validation/ — findings, not just failures

| Example | Shows |
|---------|-------|
| `signup` | A record validated field by field: predicates composed with `logic`, failures collected as findings. |

## requests/ — HTTP through the App

| Example | Shows |
|---------|-------|
| `health-check` | `request.get` and a guard over the response status. |
| `github-score` | Fetch, `codec.json_parse`, `value.get` into the body, arithmetic over the result. |

## data/ — applications over a workspace

These run against a SQLite workspace (`.workspaces/workspace.db` by
default, `--workspace <path>` to choose) and are **safe to run over and
over** — that is the point. Each uses the ensure pattern: check
`resource.find` for its resource, create the schema only when missing.

| Example | Shows |
|---------|-------|
| `inventory` | A restock loop. Ensures the schema, then **upserts**: `record.find` by name feeds a `flow.conditional` that either `record.update`s the quantity (+5 widgets, +12 gadgets per run) or `record.create`s the first batch. Ends on a filtered, ordered `record.find`. |
| `leaderboard` | An arcade high-score table. Every run registers `player-N` (N from `record.count`, spliced into text via `codec.json_print` + `text.replace`), rolls an `effect.random` score (floored by composition: `x − (x mod 1)`), and returns the top five by score. |

```sh
$ ./bin/ruthless run examples/data/leaderboard.rp --json 2>/dev/null | jq -c '.[].values'
{"name":"player-2","score":52}
{"name":"player-1","score":20}
```

Run it again and the table grows.
