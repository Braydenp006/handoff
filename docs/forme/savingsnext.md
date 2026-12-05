# Savings — what is left, and how it should work

Written 2026-12-03, after the session that added the typed price table. This file
is a spec, not a changelog: it says what to build next, in what order, with the
rules that keep the numbers honest.

Two things are built and should not be rebuilt:

- **The measured half** (benchmark tab 5, `handoff benchmark show`): with `claude`
  in a sweep, each row carries `saved` = claude's *reported* cost for the same
  brief minus this row's, claimed only where both reported a cost and both passed
  every sample they finished.
- **The typed price table** (`handoff prices`): `prices.<model>.{in,out,cache_read}`
  in USD per million tokens, stamped with the day it was typed, plus a display
  currency (`currency.code`, `currency.per_usd`) typed the same way. `--tokens
  IN,OUT [--cache-read N]` prices one token count, and a model a configured
  worker asks for but nobody priced is listed as `not priced`.

What is missing is the part those two enable: **estimates**, the **tally**, and
the **recommendations**. In that order — each needs the one before it.

---

## 1. What claude would have cost, estimated from our own runs

The question this answers: *"this brief cost me two cents on vibe — what would it
have cost if claude had done it?"* It is the question a subscription worker can
never answer from the worker's own report, because a subscription reports nothing.

### The data is already on disk

`.handoff/usage.csv`, one row per run, has everything an estimate needs:

| column | use |
| --- | --- |
| `input_tokens`, `output_tokens`, `cache_read_tokens` | what to multiply the price by |
| `total_tokens` | the sanity check (`in + out + cache` by the worker's own accounting, which does not always add up) |
| `cost_usd` | the measured figure when the worker reported one |
| `model_requested`, `model_used`, `provider` | which price row applies |
| `acceptance`, `timestamp`, `branch` | whether to count the run at all |

`handoff benchmark`'s stored run objects keep the same numbers per sample
(`tokens.input/output/cache_read/total`), so the sweep table and the tally can be
computed from one place.

### The rule

An estimate is `tokens × price`, where both sides are named:

- the **price** is a typed row, so it carries `as_of` and the model it belongs to;
- the **tokens** are the run's own accounting, not a guess.

Three cases, and they never touch each other:

| case | value | printed as |
| --- | --- | --- |
| the worker reported a cost | that number | `$0.02` |
| no reported cost, the model is priced | tokens × price | `~$0.31` |
| no reported cost, the model is not priced | nothing | `n/a` + the reason, and `handoff prices` shows the row to fill in |

**Measured always wins.** If a worker reported a cost, its price row is not
consulted at all — a table that overwrote a real invoice with an estimate would be
worse than no table.

**Never summed across the boundary.** In JSON, a saving is
`{measured_usd, estimated_usd, usd}` where `usd` is filled only when the whole
figure is one kind, or when the caller asks for a mixed total and gets
`mixed: true` back. A single number that hides which half was inferred is the one
thing this feature must not produce.

### Which claude model is the baseline

It must be named, and never defaulted silently:

1. the `claude` sample's `model_requested` in the same sweep, when claude ran;
2. otherwise the model configured for the `claude` worker
   (`workers.claude.model`), which is a decision somebody made;
3. otherwise no baseline, and the row says *"no claude model is configured:
   set workers.claude.model or add claude to --workers"*.

### Cache reads

Priced at `prices.<model>.cache_read` when that field exists. When it does not,
cache tokens are **excluded from the estimate** and the row says
`cache unpriced` — multiplying them by the input rate would silently overstate
every estimate that ever hit a cache.

### Where it shows

- **Benchmark tab 5 and `handoff benchmark show`**: the `saved` column accepts an
  estimated side, printed `~$0.31`; the `n/a because:` line names which side was
  estimated and which model was priced.
- **`handoff prices --tokens`** already does one figure by hand; it stays the
  primitive every other surface calls rather than a fourth implementation.
- **`handoff-report`**: the same per-run figure, aggregated.

### Tests to add

- exact arithmetic for a known token count and price, in USD and in a display
  currency (two of these already exist for `handoff prices`);
- a reported cost beats a price row (the row must not appear in the output);
- an unpriced model yields `n/a` with its reason, never `$0.00`;
- cache tokens unpriced → excluded, with `cache unpriced` in the reason;
- a sweep with no claude sample and no configured claude model → no baseline.

### Open decision

Should estimating be opt-in (`savings.estimate: true`)? The recommendation here is
**no**: an estimate is labelled on every surface (`~`, `estimated_usd`, "esp"),
and a feature nobody can find is not a feature. If it ever needs an off switch,
it is a `config --user set` key, not a flag on four commands.

---

## 2. The tally: money and claude tokens

The design's §4 asks for "estimated cost and savings" on the Overview. Two
different numbers, and they need different treatment.

### Money saved

Sum of `(baseline − actual)` over runs in a window, per §1's rules:

- only runs that **passed** (`acceptance` starts with `PASS`), because a cheap
  failure is not a saving;
- each side measured when reported, estimated when priced, `n/a` otherwise;
- the total carries `measured_rows` / `estimated_rows`, and prints `mixed` when
  both are present so nobody reads an inferred total as an invoiced one.

Window: `--since DATE` on `handoff-report` already exists and is the natural
flag; the default stays "everything on disk".

### Claude tokens saved

This needs no price at all and is the more convincing number for a subscription
user: the tokens handoff never sent to claude. `sum(total_tokens)` over the runs
whose worker was not `claude`, in the same window. It is a fact, not an estimate,
and it should be printed as one.

Worth pairing it with what it replaced: `tokens_sent_to_claude` for the same
window, so the line reads `1.2M tokens delegated, 180K sent to claude`.

### Where it shows

- `handoff-report --json` gains `savings: {window, money: {...}, tokens: {...}}`,
  and its prose gains two lines under the totals.
- `handoff status --json` gains the same object (a screen reads status, never the
  csv), so **Overview** can print it without a second call.
- The design's **Savings** tab becomes worth its own screen at that point: one
  line per worker, the window, and the caveat.
- The TUI's Planned view stops carrying a Savings entry.

### The machine-wide problem

`$XDG_STATE_HOME/handoff/spend.csv` (the ledger, machine-wide) records
`total_tokens` but **not** the input/output/cache split, so an estimate cannot be
made from it. Two options, and the cheap one wins:

1. add `input_tokens,output_tokens,cache_read_tokens` to the ledger's header, with
   the same "a missing column reads as zero" rule the report already uses
   (recommended: one line at write time, no migration);
2. or leave the ledger measured-only and say so, which makes the machine-wide tally
   systematically understate savings.

### Tests to add

- a window (`--since`) includes and excludes the right rows;
- a failed run contributes no saving;
- a mixed window prints `mixed`, and its `measured_rows`/`estimated_rows` add up;
- the token tally counts exactly the non-claude `total_tokens` in the window;
- `status` and `handoff-report` agree on the same repo (one aggregation, two
  renderings — the rule the quota object already follows).

---

## 3. Recommendations, and the marketplace that shows them

The design's end goal (§6) is not a table, it is an answer: *which worker should
this brief go to?* That needs three things that do not exist yet.

### A definition of "better"

Pass rate first, then cost per **passed** sample, then median time. Never a
single blended score, and never on fewer than three samples per combination —
one sweep on one brief is not evidence, and the current view says so.

### A category

A brief has no category today. Add an optional `Category:` line to the brief
(`ui`, `test`, `refactor`, `docs`, …), stored in the benchmark manifest beside
`brief_title`, so two sweeps of two different briefs can be compared when they
are the same kind of work. A sweep without one is `general`, and
recommendations do not cross categories.

### Where it shows

- **Marketplace tab**: each worker card gains `best for: ui (3 sweeps, 92% pass,
  ~$0.02/sample)` or `not enough samples yet (1 of 3)`.
- A recommendation **never writes** `default_worker`. It prints the command
  (`handoff config --user set default_worker vibe`) and says what it is based on.
  The design's principle 4 is "measured performance", not "automatic
  reconfiguration".

### The marketplace registry is still a product decision

Today a worker is a file in `share/workers/` plus `handoff config add-worker`.
A registry means an index somewhere (a URL, a bundled catalogue, a git repo) and
a trust story for the adapter scripts it hands you. Nothing here should guess
that; the tab keeps listing the manual workaround until the decision is made.

### Tests to add

- fewer than three samples → no recommendation, with the count;
- a cheaper worker with a worse pass rate is not recommended;
- categories do not cross;
- the recommendation prints a command and changes no config (read the config
  before and after — it must be byte-identical).

---

## What will not be built, and why

- **Fetched prices or exchange rates.** A vendor's page is the only authority on
  its price, and nothing here can verify one; a fetched rate would be a second
  inferred number with its own silent drift. Prices and rates are typed, stamped,
  and shown with their age.
- **An estimate that passes for a measurement.** Every surface prints `~` for an
  estimate, `estimated_usd` beside `measured_usd`, and a reason where neither
  exists.
- **A recommendation from one sweep.** Three samples per combination, or it says
  how many are missing.
