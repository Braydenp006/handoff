# Next steps: other orchestrators, and handing off more

Written 2026-12-05, from what the Claude sessions of that day did by hand.

## 1. Codex and agy as orchestrators

Today Claude Code is the only orchestrator: it plans, writes briefs, runs
`handoff`, reviews each diff and merges. What it relies on, and what codex and
agy would need to match it:

| Claude has | How | agy | codex |
| --- | --- | --- | --- |
| the `handoff-brief` and `handoff-tests` skills | the plugin | `agy plugin install` converts the Claude plugin (validated 2026-12-05: "converts it, but it doesn't load as is"); check that both skills load | check whether codex loads skills; otherwise inline both into `AGENTS.md` |
| the session hint: plan and delegate by default | the plugin's SessionStart hook | check whether the conversion keeps the hook; otherwise a `GEMINI.md`/`AGENTS.md` rule | an `AGENTS.md` rule |
| the working rules: mark every merge, parallel batches of 3, vibe slim, deepseek-flash default | Claude's own memory files | copy into the rules file | copy into `AGENTS.md` |
| background runs and a notice when one ends | the harness's background tasks | find agy's equivalent, or `handoff wait` (below) | same |
| reviewing the diff, not the summary | the skill text | same skill text | same |

Two traps: an agy orchestrator must not hand work to the agy worker (both
spend the same Google AI Pro quota), and the "saved vs claude" figures assume
Claude is the expensive side, which a subscription orchestrator changes.

**Measure it, don't assume it.** Give each orchestrator the same planning
request (one recorded in this repo's history) and compare: first-try pass rate
of the briefs it writes, the steps and tokens of the runs it spawns, how many
merges needed a fix (`handoff mark`), and its own usage. A benchmark category
`orchestration` would hold the requests.

## 2. Hand off more, to save time and Claude's usage

What the 2026-12-05 sessions still did in Claude's own context, by cost:

1. **Merging.** Every merge was the same steps: `git diff | git apply -3` from
   the worktree, copy the untracked test files, run the new tests plus the ones
   covering the touched files, `handoff mark`. That needs no model at all: a
   `handoff merge <branch>` command would do it and print one line.
2. **Waiting.** Claude polled run outputs with shell loops. `handoff wait
   [branch…]` that blocks until the runs end and prints one verdict line each
   would replace the loops.
3. **Scouting a brief.** Most of the tokens before a brief were spent finding
   the functions and line numbers for `Where to look:`. A cheap `research`
   worker could return exactly that line for a named change.
4. **First-pass review.** `handoff review <branch>` before Claude reads the
   diff, so Claude checks only the flagged hunks of a long diff.
5. **Research over docs.** The Planned list itself was built by a worker
   reading docs/ (one run hit its turn cap: split by file set).
6. **Test-failure triage.** When the full suite fails, a worker reads the
   failing case's log and reports cause and fix; Claude decides.

Track each one's effect the same way as everything else: the run log, and the
tokens Claude did not spend.

## 3. Repo reconnaissance: use graphify, don't build a map

The reconnaissance idea in automation.md §3.1 splits in two:

- **Structure** (layout, languages, what defines and calls what): graphify.
  Code is parsed with no model (`--code-only`, or `graphify update .`, which also
  runs offline). Docs, papers and images go through a model: run from a Claude
  session that spends Claude's tokens, so use the headless route instead,
  `GEMINI_API_KEY=... graphify extract . --backend gemini`, which spends the
  Gemini key's quota. Measured 2026-12-05 on this repo: 156 code files and 34
  docs in 10 s, 1042 nodes, about 40K tokens in (a full first pass was 90K; use
  `--token-budget 12000` or the model skips half the docs). Put fixtures in
  `.graphifyignore` (here `test/benchmarks/`) and `graphify-out/` in `.gitignore`.
  Nodes carry `source_location` (`L78`), so a brief's `Where to look:` can be
  filled from `graphify query "<question>" --budget 1500`. Queries are noisy:
  they return related functions, not the single answer, so read the hit's lines.
- **What changes by the minute** (git state, open runs, verdicts, briefs not yet
  run): `handoff digest`, shown at session start per repo.

So handoff builds no map of its own. Done 2026-12-06: the brief and tests skills
query `graphify-out/` first, the digest says the graph is there and how old it is,
and graphs exist for handoff and the five other public or code-heavy repos under
~/Projects (the private one, bike&hammer, was built code-only, so nothing left the
machine). The key lives in `~/.config/graphify/gemini.key`
(mode 600), read at run time and never printed.
