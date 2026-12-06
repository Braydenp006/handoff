# Workers

[← back to the README](../README.md)

## Workers

`--worker` names a file in `share/workers/`, not a hardcoded CLI. Each adapter
wraps one CLI and the harness knows nothing else about it:

| Adapter | CLI | Resumes with | Effort flag |
| --- | --- | --- | --- |
| `agy` | Gemini Hydrogen | `--conversation` | `--effort` |
| `vibe` | Mistral Vibe | `--resume` | `--thinking` |
| `copilot` | GitHub Copilot | `--resume` | none |
| `opencode` | OpenCode | `--session` | none (model variant) |
| `codex` | OpenAI Codex CLI | `resume` subcommand | `-c model_reasoning_effort` |
| `claude` | Claude Code | `--resume` | `--effort` |

An adapter sets a little metadata (`adapter_provider`, `adapter_resume_flag`,
`adapter_effort_flag`, `adapter_raw`) and three functions — `adapter_validate`,
`adapter_args`, `adapter_parse` — plus an optional `adapter_cap`. Adding a
provider means adding a file; `handoff init` then scaffolds it in new repos and
`handoff doctor` lists it. The full contract is in
[`share/workers/README.md`](../share/workers/README.md).

`opencode` was verified end to end: `opencode run --help` (v2.4.3) for the flags,
then a real headless run through the harness for the `--format json` event
stream. `codex` and `claude` have flags verified from `codex exec --help`
(0.172.0) and `claude --help` (2.1.332) with output parsed defensively;
`copilot` is documented flags only, not yet run here.

**Providers are not workers.** OpenRouter, xAI, Meta/Llama and any router have no
agent loop of their own, so there is nothing to wrap. Either set
`--model provider/model` on an adapter that already exists, or copy a preset from
`share/workers/templates/` — `openrouter.sh`, `grok.sh` and `meta.sh` are thin
aliases over the verified `opencode` adapter, so they cannot rot on their own
parser. A new *CLI* is a copy of `templates/_template.sh`: the checklist, the
canonical result shape and the provider matrix are in
[`share/workers/templates/README.md`](../share/workers/templates/README.md).
Templates start with `adapter_ready=0` and refuse to run, and `handoff doctor`
reports one as a warning, so an unfinished adapter cannot pass for a working one.

A repo can ship its own adapter at `.handoff/workers/<name>.sh`, but it is only
read with `HANDOFF_ALLOW_REPO_WORKERS=1`: sourcing one runs that repository's
shell with your permissions.

### Vibe: a slimmer session (recommended)

Every step a worker takes re-sends Vibe's own system prompt and the
definitions of all 25 of its tools before any of the task, so that fixed part
is paid again on every step. A handoff only needs to read, write, edit and run
a command, so one setting trims the rest:

```bash
handoff config set workers.vibe.slim true          # this repo
handoff config --user set workers.vibe.slim true   # every repo on this machine
```

On a new session this passes `--enabled-tools read_file write_file edit bash`
(Vibe searches through `bash`; it has no `grep` tool) and
`--system-prompt-file share/workers/vibe-system.md`, a four-line prompt in place
of Vibe's own. A resumed round keeps what the session started with. Your own
Vibe sessions are unaffected: nothing is written to `~/.vibe`.

Measured on 2026-12-03 (deepseek-v4-1-flash-1017, one call, empty repo):

| session | input tokens per call |
| --- | --- |
| Vibe's defaults | 8,709 |
| four tools | 7,842 (−10%) |
| four tools + the short prompt (`slim`) | 6,085 (**−30%**) |

In real handoffs the gap is larger than the per-call figure, because the
short prompt also keeps the worker from re-reading its own edits and running
extra commands. Two runs of similar size, both with briefs written to the
`handoff-brief` skill: 17 steps and 333K tokens without slim, **8 steps and
98K tokens with it**, both passing first try. **Turn it on for every repo that
uses vibe** (`--user`); it stays opt-in only so that an upgrade never changes
how your runs behave without you choosing it.

A 17-step run spends about 45K fewer tokens on the fixed part alone. What is
left is Vibe's built-in plugin catalogue and tool guides, which no flag turns
off. The trade-off: Vibe's own prompt teaches it its tools and conventions, so
watch the first few slim runs' `steps` in `.handoff/usage.csv`. If they rise,
turn it off again with `set workers.vibe.slim false`.

A second, separate brake: `handoff config set workers.vibe.max_tokens 500000`
passes Vibe's `--max-tokens` on every round, so a run that goes wrong stops at a
token budget instead of running to the turn cap. It saves nothing on a run that
goes right; it bounds the one that does not.

### Codex and Copilot: the same trim

`workers.codex.slim` and `workers.copilot.slim` do the same job for those CLIs,
on a new session only:

- codex: `--disable` for the browser, computer-use, image, sub-agent, app,
  plugin, goal and search features; `web_search="disabled"`;
  `project_doc_max_bytes=0` (no AGENTS.md); and the short worker prompt in
  `share/workers/vibe-system.md` as `model_instructions_file`.
- copilot: `--excluded-tools` for web, sub-agents, workflows, SQL, docs and
  semantic search; `--disable-builtin-mcps`; `--no-custom-instructions`.

Measured on an early bugfix fixture (since retired), two runs each, all passing
(2026-12-04): codex fell from ~58.8K to ~24.7K tokens a run (-58%), and its
fixed cost per request from 13.4K to 6.0K input tokens; copilot fell from
63-81K to 31-39K input tokens for the same 4-5 steps (-51%). Copilot's quota
counts premium requests, not tokens, so there the gain is speed, not allowance.

```bash
handoff config --user set workers.codex.slim true
handoff config --user set workers.copilot.slim true
```
