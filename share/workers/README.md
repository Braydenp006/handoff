# Worker adapters

One file per worker CLI. `bin/handoff` names the file after the worker, sources
it, and calls the functions below; it knows nothing else about the CLI. Adding a
worker means adding a file here — no change to the harness.

```text
share/workers/<name>.sh
```

`<name>` is what `--worker` and `.handoff.json`'s `default_worker` accept, and
the file must define:

| Name | Kind | Meaning |
| --- | --- | --- |
| `adapter_provider` | string | the provider that bills the model (`google`, `mistral`, `github`, `""` when unknown) |
| `adapter_resume_flag` | string | the flag that resumes a session, `""` if the CLI cannot |
| `adapter_effort_flag` | string | the flag that sets reasoning effort, `""` if the CLI cannot |
| `adapter_raw` | string | file under the run directory that receives the CLI's stdout |
| `adapter_sandbox_flag` | string | the sandbox flag, `""` if the CLI has none |
| `adapter_state_paths` | array | paths the CLI must write (its sessions, logins); the harness sandbox makes them writable |
| `adapter_help` | string | a subcommand whose `--help` lists the resume token (codex: `exec`) |
| `adapter_ready` | `0`/`1` | `0` refuses to run: use it while the file is still a template |
| `adapter_validate` | function | refuse incompatible flags; print to stderr and `return 1` |
| `adapter_args` | function | set the `ARGS` array for one round |
| `adapter_parse` | function | write the canonical `last-run.json` (no-op if stdout is already it) |
| `adapter_cap` | function | optional: print the cap name if this round stopped on one |
| `adapter_models` | function | optional: print the model ids this CLI offers, or how to choose one |
| `adapter_quota` | function | optional: print what this CLI says is left, read from disk |
| `adapter_quota_probe` | function | optional: same object, but asking the provider over the network |

## The models hook

`handoff models` (and the setup wizard, and the TUI) calls `adapter_models` to
find out what a worker offers. It prints **one line per model** — `<id>` or
`<id>\t<label>` — and returns 0:

```text
gemini-4-hydrogen-high	Gemini 4 Hydrogen (High)
```

A CLI that cannot be asked returns **1 and prints the instructions a person
needs instead**, which is the honest answer for most of them. `agy` and
`opencode` publish a list; `claude models` is a *prompt* that spends a request,
`codex models` expects a terminal, and copilot has no such subcommand. Never
guess at a CLI's surface here: a wrong `$cli models` costs money or hangs.
Return 4 (or omit the function) when you have nothing to say at all.

Discovery rule for the adapter author: only implement what you ran yourself, and
put the exact command in the instructions, so the message is actionable:

```bash
adapter_models() {
  printf '%s\n' \
    "copilot has no non-interactive listing command." \
    "It takes --model <name>, or 'auto' to let it pick per task:" \
    "  handoff config set workers.copilot.default auto"
  return 1
}
```

The harness runs this under `timeout` (20s), never for a CLI that is not on
PATH, caches a successful list for a day under `XDG_CACHE_HOME`, and prints the
instructions as an answer rather than as an error.

## Quota hooks

`handoff quota` (and the TUI's quota section) calls these. Both are optional: an
adapter without them is a worker with no published allowance, which is a stated
gap and not an error. Each prints **one JSON object** and nothing else:

```json
{
  "source": "where this came from, in a few words",
  "observed_at": "2026-12-03T10:00:00Z",
  "reason": null,
  "windows": [
    {
      "kind": "rolling",          // rolling | monthly | prepaid
      "label": "5h",
      "window_s": 18000,
      "used_percentage": 37.0,    // null when the source gives no percentage
      "resets_at": "2026-12-03T15:00:00Z",
      "limit": null, "used": null, "remaining": null, "unit": null,
      "note": "as of the last token_count event"
    }
  ]
}
```

`{"reason": "..."}` with no windows is the honest answer for a CLI that
publishes nothing. The harness fills `remaining_percentage`, `age_s`, `stale`,
`resets_in_s` and the worker's own config facts, so an adapter never computes
them. Rules that matter:

- **`adapter_quota` reads files, never the network.** `codex.sh` reads its own
  rollout JSONL; `claude.sh` reads the last `rate_limit_info` it logged.
- **`adapter_quota_probe` runs by default** (quota mode is `live` out of the
  box, because that is the only way the numbers exist), so it spends one request
  per ttl. `handoff quota --local`, `HANDOFF_QUOTA_MODE=local`, or
  `handoff config --user set quota.mode local` turns it off. If it uses the CLI's
  stored credential, read it, pass it as a header, and never print it: a failure
  belongs on stderr as one sentence.
- **A probe may ask the CLI itself.** `agy` has no on-disk write of its own, so
  its probe runs `agy usage --json` and converts the fractions it prints. Two
  rules for that: install nothing — say what is needed instead, in the `reason`
  ("… needs agy 1.5.22 or newer") — and treat the output as untrusted input,
  since a missing field must stay `null`.
- **Exit 0 with output, or non-zero with a message.** Exit codes 3/4 mean "no
  such hook" and are treated as a gap, and a failed probe falls back to the
  on-disk reading with the failure as its `reason`.
- Timestamps are ISO-8601 with a `Z` or an offset. Nothing is invented: an
  unknown percentage stays `null` and the bar is not drawn.

## Globals the harness provides

Read-only for adapters: `WORKER_CMD`, `SCHEMA`, `RUN_DIR`, `TIMEOUT`,
`ROUND_TIMEOUT`, `ROUND_MAX_TURNS`, `MAX_TURNS`, `MAX_PRICE`, `SANDBOX`, `MODEL`,
`EFFORT`, `WORKER_EXIT` (after the round). `adapter_args` receives the prompt and
the session id to resume as `$1` and `$2`.

## The canonical result

`adapter_parse` must leave `$RUN_DIR/last-run.json` holding one object:

```json
{
  "status": "SUCCESS",
  "response": "<the final report JSON, as text>",
  "usage": {"input_tokens": 0, "cache_read_tokens": 0, "output_tokens": 0,
            "thinking_tokens": 0, "total_tokens": 0},
  "conversation_id": "<id to resume, or empty>",
  "steps": 0,
  "cost_usd": 0,
  "outcome": "finished",
  "model_used": "<the model the CLI actually used>",
  "provider": "<the provider that billed it, or empty>"
}
```

`model_used` matters: a CLI resolves aliases, so it is often not the string the
caller asked for, and comparing cost across workers is meaningless without both.
Leave `cost_usd` at 0 when the provider does not report it — a made-up number is
worse than a missing one.

`status` is `SUCCESS` only when the round finished on its own. `outcome` carries
the CLI's own vocabulary; the harness resumes a session only on `turn_limit` or
`deadline`, because a context limit or a spent budget would just fail again.

## Starting points

`templates/_template.sh` is the skeleton; `templates/<provider>.sh` are presets
for providers reached through a shipped CLI, and `templates/commandcode.sh` is an
unfinished skeleton that refuses to run. See
[templates/README.md](templates/README.md) for the provider matrix and the
five-minute checklist.

## Repo-local adapters

`.handoff/workers/<name>.sh` is read only when `HANDOFF_ALLOW_REPO_WORKERS=1`,
because sourcing one runs that repository's shell with your permissions. Adapters
shipped here are as trusted as the rest of this plugin.
