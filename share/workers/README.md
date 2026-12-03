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
| `adapter_help` | string | a subcommand whose `--help` lists the resume token (codex: `exec`) |
| `adapter_ready` | `0`/`1` | `0` refuses to run: use it while the file is still a template |
| `adapter_validate` | function | refuse incompatible flags; print to stderr and `return 1` |
| `adapter_args` | function | set the `ARGS` array for one round |
| `adapter_parse` | function | write the canonical `last-run.json` (no-op if stdout is already it) |
| `adapter_cap` | function | optional: print the cap name if this round stopped on one |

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
