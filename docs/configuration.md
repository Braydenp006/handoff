# Configuration

[← back to the README](../README.md)

## Set up a machine and a repo

The first run of `handoff` on a terminal opens the setup screen before the
interface — one window, the wizard first and the interface when it closes, which
is what `handoff-tui --first-run` does on its own. After that it is `w`,
`handoff-tui --setup` (the wizard alone, for when that is all you want), or the
line-based `handoff init` for a pipe, a script and CI. One interview, two front
ends: the screen is a form (lists of workers and model ids, a review stage that
shows every change before it is written), and the line version asks the same
questions in words. Neither spends quota.

The form is five stages — environment, workers, models, execution, review —
drawn as one column centred in the terminal, with the row under the cursor in
reverse video. Execution holds both how a run behaves and what it may not
touch, one row per setting with a line saying what the selected one does. When
vibe is configured it also has `vibe: slim session`, which space toggles (see
[Vibe: a slimmer session](workers.md#vibe-a-slimmer-session-recommended)). On
the models stage the catalogue is asked for in the background, so the stage
opens at once and fills in as each CLI answers; a CLI with no listing command
gets its instructions and a box under them to type the ids into, and they are
written exactly as `handoff config set workers.<name>.models` would.

```bash
handoff init     # the wizard: workers, models, allowances, protected paths
handoff doctor   # check everything a run assumes, in one pass
```

To walk through the wizard without touching this machine's `~/.config/handoff`,
`test/try-wizard.sh` builds a throwaway repo and points the config, cache and
state at a directory beside it: `--keep` leaves the sandbox behind so you can
poke at what was written, and `--line` runs the older interview instead of the
screen.

The seven steps are what this machine has, where claude code is, which worker
CLIs to use and their models, how a run behaves, what each allowance is, which
paths a worker may never write, and a check of the result.

The model question is answered from `handoff models`. `agy` and `opencode`
publish a catalogue, so the wizard prints it and you pick by number — several
ids if you want them, then which one is the default. The other CLIs have no
listing command (`claude models` is a prompt that spends a request), so their
adapter prints how to choose one there and the wizard takes the ids you type.
Either way the answer is written through `handoff config`, which is what the
wizard shows:

```text
 3/7  workers
  a worker is a CLI that does the edit. One adapter ships per provider;
  only the ones on PATH are offered here.

  use agy? [Y/n]:     agy offers 4 model(s):
      1. gemini-4-hydrogen-high
      2. gemini-4-hydrogen-xhigh
      3. gemini-4-hydrogen-medium
      4. gemini-4-hydrogen-low

  models to use for agy (numbers or all): 1,2
    which one should a run use by default?
      1. gemini-4-hydrogen-high
      2. gemini-4-hydrogen-xhigh
  default model for agy (number, empty = 1 = gemini-4-hydrogen-high): 2

  agy keeps its allowance in its own /usage and writes no number down.
  antigravity-usage (npm, MIT) reads the same account; without it agy's
  quota row says why it has no figure.
  install antigravity-usage now (npm install -g)? [y/N]: n
  use claude? [Y/n]: y
    handoff cannot ask claude for its models. Its adapter says how:
      claude has no listing command (typing 'claude models' sends a prompt, so
      handoff does not). In a session, /model shows what this account has and
      switches to it; from here, name the id you want:
        handoff config set workers.claude.default <id>   (passed as --model)
  model ids for claude, comma separated (empty = the CLI's own default): claude-opus-5-5

 5/7  allowances
  display currency for prices and estimates (3-letter code, empty = USD) [USD]: CAD
  = 1 USD = 1.42597 CAD   (ecb reference rate, 2026-12-04)
    press enter to use it, or type your own rate
  how many CAD per USD (empty = leave it out, so amounts stay in USD) [1.42597]:
```

Three rules hold it together. **Every answer is written as you give it**, through
`handoff config` — the only writer of either config file — so stopping at `q`
keeps what is already written and a second run asks only what is still
unanswered (an all-enter re-run leaves `/.handoff.json` byte for byte the same).
**It never asks for a credential**: each worker keeps its own login, and the
optional `antigravity-usage` helper is installed only after a `y`, with its own
`login` left to you. **It does not spend quota**: step 7 is `handoff doctor`,
which is local checks and a cached reading. The one request it may make is for
the display rate, which is published — `handoff currency` asks again at any time,
and a rate you type yourself wins.

Two config keys exist because the wizard needed them:

```bash
handoff config set forbidden "src/legacy/, vendor/"   # prefixes, repo-relative
handoff config set refuse_if_exists ".env, data/"     # must not exist before a run
```

An answer with no terminal keeps the old behaviour exactly — `handoff init` on a
pipe, in a script or in CI writes the starter `.handoff.json` and the
`.handoff/` ignore rule and asks nothing. `--yes` asks for that on a terminal,
`--wizard` asks for the questions on a pipe (the answers come from stdin, which
is how the tests drive it), `--force` replaces an existing config, and `--json`
puts one object on stdout with the interview on stderr. `HANDOFF_SKIP_WIZARD=1`
turns the first-run gate off for a scripted terminal.

`handoff doctor` prints one line per check and exits 1 if a required one fails:

```text
handoff doctor
  ✓ git                  2.56.1
  ✓ jq                   jq-1.8.2
  ✓ timeout              (GNU coreutils) 9.12
  ✓ sha256sum            share/ is hashed before and after each run
  ✓ repository           /home/you/app
  ✓ first commit         999b5a8
  ✓ config               /home/you/app/.handoff.json
  ✓ config json          valid
  ✓ default_worker       agy
  ✓ worker: agy          /usr/local/bin/agy
  ✓ numeric settings     timeouts, continue, warnings, preflight
  ✓ forbidden            3 path(s)
  ! forbidden paths      not in the tree: src/protected/
  ✓ .handoff ignored     git ignores .handoff/
  ...
DOCTOR: OK
```

It checks git, jq and GNU `timeout` (the only brake on a hung worker), that the
repo has a commit, that the config parses, that `default_worker` is a real
adapter whose binary is on `PATH`, that the numbers the script validates by hand
are numbers, that `continue.rounds` is 0–9 and the worker actually supports the
resume flag it needs, that the worker card, schema and hooks exist and are
executable, and that git ignores `.handoff/`. A `!` is a warning: a
`refuse_if_exists` path that is present, a `forbidden[]` entry that does not
exist (a typo is a path you think is protected but is not), a missing
`sha256sum` (the share/ tamper check would be off), or an old `usage.csv` header
the next run will migrate.

Failures say what to do (`missing; run: handoff init`). `--json` prints one
object with `ok`, `passed`, `failed`, `warnings` and a `checks` array, for CI:
`handoff doctor --json | jq -e .ok`.

## Machine defaults and per-repo settings

Run `handoff config` (or the TUI's setup screen) **outside a git repo** and you
edit the machine defaults in `~/.config/handoff/config.json`. `handoff init`
copies them (`default_worker`, `workers`, `routing`, `timeouts`, `continue`,
`warnings`, `preflight`) into each new repo's `.handoff.json`. Inside a repo,
`handoff config` edits that repo's file only. Repo-only keys (`forbidden`,
`refuse_if_exists`, `branch_prefix`) can only be set inside a repo.

## Per-repo config

Every repo needs a tracked `.handoff.json` at its root:

```json
{
  "forbidden": ["src/protected/", ".handoff.json"],
  "refuse_if_exists": [".env", "secrets"],
  "allow_refuse_env": "HANDOFF_ALLOW_SECRETS",
  "branch_prefix": "handoff/",
  "default_worker": "agy",
  "workers": {
    "agy": { "model": "gemini-4-hydrogen-high" },
    "vibe": {
      "model": "deepseek-v4-1-flash-1017",
      "provider": "mistral",
      "max_turns": 20,
      "max_price": 0.5
    },
    "copilot": {},
    "opencode": { "model": "zai/glm-5-3#high" }
  },
  "timeouts": { "worker": 420, "accept": 600 },
  "continue": { "rounds": 0 },
  "warnings": { "files": 25, "cache_read_tokens": 1000000 },
  "preflight": { "max_lines": 30, "max_read_only": 12 }
}
```

- `forbidden` — prefixes the worker must never change. A brief whose `Scope:`
  names one is refused; a run that touches one exits 4.
- `refuse_if_exists` — paths that must not exist while a run starts, such as
  real user data or secrets. The matching `allow_refuse_env` variable bypasses
  the check for sample data only.
- `workers` — keyed by adapter name (`agy`, `vibe`, `copilot`, `opencode`, or
  any file in `share/workers/`). `command` overrides the executable name;
  `model` is passed to the worker; `provider` names who bills it, for the usage
  log, when the adapter cannot tell; `effort`, `max_turns` and `max_price` are
  optional. `"enabled": false` keeps a worker configured but refuses to run it —
  that is what the TUI's enable/disable toggle writes, and `doctor` warns about a
  disabled default.
- `warnings` — thresholds for the "heavy run" and "large change" warnings.
- `continue` — `rounds` is how many times a capped worker may be resumed;
  `budget` is the total worker seconds across all rounds. Both can be overridden
  per run. Default: no resume rounds and a budget of
  `timeouts.worker × (rounds + 1)`.
- `preflight` — warn when a brief is longer than `max_lines` or its `Read only:`
  names more than `max_read_only` entries. `Scope:` is required, and any
  `Requires:` command is checked before branching.
- `quota` — optional, and only an **override**: an allowance is a property of the
  worker's account, so `mode` and `ttl` belong to the machine
  (`handoff config --user`, see [Quota](costs.md#quota)). Set `{"quota": {"mode":
  "local"}}` here when one repo must never probe.

Add `.handoff/` to `.gitignore`; it holds briefs, reports, `usage.csv`, the
run artifacts under `runs/<branch>/` and the worktrees under `worktrees/`.
`examples/.handoff.json` is a starting point.

Edit the file by hand, or through the one command that writes it — the TUI's
worker screen calls these, and nothing else writes the config:

```bash
handoff config                                  # show it
handoff config set default_worker vibe          # one dotted key at a time
handoff config set workers.vibe.default glm-5   # (an empty value clears it)
handoff config set workers.vibe.models glm-5,mistral-large-4-0,ministral-14b-latest
handoff config add-worker opencode --model zai/glm-5-3#high
handoff config enable vibe | handoff config disable vibe
handoff config remove-worker codex              # the adapter file stays
```

A key is never interpolated into the jq program that does the edit, values are
typed by key (a number key rejects a word), the result is parsed before it
lands, and the file keeps its permissions. `add-worker` refuses a name with no
adapter file, so a config entry cannot pretend to be an installed worker.

For students you can get copilot, and agy integration for free using your student
email. You can also pay 6 bucks a month for the student vibe subscription and get
$150 of deepseek api credits to use for flash, plus other models like glm for more
reasoning work if you need. This is the stack I use, but you can modify this to use
any workers that work better in your stack / scenario, also let me know if you find
a better deal for students :)
