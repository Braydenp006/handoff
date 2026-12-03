# Adapter templates

An **adapter wraps a CLI**. A provider alone is not a worker: something has to
read the repo, edit files, run the acceptance command and report back. So there
are two jobs here, and they are not the same:

| You want… | Do this |
| --- | --- |
| a provider that an existing CLI can drive (OpenRouter, xAI, Ollama, a router) | set `--model provider/model` on a shipped adapter, or use a preset below — **no new file** |
| a new CLI (its own flags, its own output format) | copy `_template.sh` to `share/workers/<name>.sh` and fill it in |

## Presets: providers without a CLI

These delegate to the verified `opencode` adapter, which owns the loop, the flags
and the event parsing; only the provider and the default model differ. Copy the
one you want into `share/workers/` (they are not loaded from here).

| Preset | Endpoint | Key | Default model |
| --- | --- | --- | --- |
| `openrouter.sh` | `https://openrouter.ai/api/v1` | `OPENROUTER_API_KEY` | `openrouter/anthropic/claude-sonnet-4.5` |
| `grok.sh` | `https://api.x.ai/v1` | `XAI_API_KEY` | `xai/grok-code-fast-1` |
| `meta.sh` | `http://localhost:11434/v1` (Ollama) | none | `ollama/qwen2.5-coder:32b` |

The key belongs where the CLI reads it (`opencode auth login`, or the provider's
env var), not in `.handoff.json`. If a provider has no CLI *and* no compatible
router, the honest answer is that there is no worker to point at yet.

## Shipped adapters

| Adapter | CLI | Status |
| --- | --- | --- |
| `agy` | Gemini Hydrogen | used daily |
| `vibe` | Mistral Vibe | used daily |
| `copilot` | GitHub Copilot CLI | flags from docs, not run here |
| `opencode` | OpenCode v2.4.3 | verified end to end (`opencode run --help` + a real run) |
| `codex` | OpenAI Codex CLI 0.172.0 | flags verified from `codex exec --help`; event shape parsed defensively |
| `claude` | Claude Code 2.1.332 | flags verified from `claude --help`; result shape parsed defensively |

## Adding a CLI in ten minutes

1. `cp share/workers/templates/_template.sh share/workers/<name>.sh`
2. Fill `adapter_provider`, `adapter_resume_flag`, `adapter_effort_flag`,
   `adapter_raw`, then `adapter_validate`, `adapter_args`, `adapter_parse`.
3. `handoff doctor` — it lists the adapter, checks the CLI is on `PATH` and that
   the resume token really exists in `<cli> --help`.
4. `handoff --dry-run brief.md` — no quota, shows the resolved command.
5. One tiny real task, then read `last-run.json`: if the tokens, cost or session
   id are zero when the CLI reports them, the field names in `adapter_parse` are
   wrong.
6. Set `adapter_ready=1`, add it to `.handoff.json`, and tell
   `handoff-report` about it by running a few real tasks.

An unfinished adapter must fail loudly. Every template starts with
`adapter_ready=0` and an `adapter_validate` that refuses to run; `handoff doctor`
reports one as a warning instead of letting it look installed.

## Rules that keep the log honest

- Never invent `cost_usd` or `model_used`. A CLI that prices a model at 0 really
  does cost 0; a provider that does not report cost leaves 0 and the report shows
  `$0.00` only because the column exists.
- Record the model the CLI **used** (`model_used`), not only the one you asked
  for: aliases resolve, and comparing prices or quality across workers without
  that pair is meaningless.
- Report `provider` only when you know it (model string, config, or the CLI).
  Otherwise leave it empty; `unknown` in the log is honest, a guess is not.
- Map every host-specific `outcome` to `turn_limit` or `deadline` if it is worth
  resuming. A context limit or a spent budget will fail again on the next round,
  so `adapter_cap` must not claim those.
