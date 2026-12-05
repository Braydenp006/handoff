# Prices, quota and credits

[← back to the README](../README.md)

## Prices, and the money you read them in

A price is the one number a vendor will not let you derive, and nothing here
fetches or ships one: `handoff prices` shows what *you* typed, when you typed it,
and refuses to invent the rest.

```bash
handoff config --user set prices.claude-sonnet-4-5.in 3        # USD per Mtok
handoff config --user set prices.claude-sonnet-4-5.out 15
handoff config --user set prices.claude-sonnet-4-5.cache_read 0.3

handoff prices                                  # the table, with each row's age
handoff prices --model claude-sonnet-4-5 --tokens 40000,3000
```

```text
handoff prices

  model                             in/Mtok   out/Mtok  cache/Mtok  as of       age
  claude-sonnet-4-5                 CA$4.11   CA$20.55     CA$0.41  2026-12-03  today
  fake-model-1                   not priced          -           -  -           -

  USD per million tokens, typed by you: no vendor price is fetched or
  shipped, and every row carries the day it was typed.
  amounts in CAD at 1.37000 per USD (rate typed 2026-12-03)
```

Three details carry the honesty of it:

- **`not priced` is a row worth seeing.** The table lists every model a
  configured worker asks for, priced or not. That row is the one to fill in.
- **The date is part of the price.** A row older than 90 days is flagged, and
  `--stale-days N` moves the line. Prices move; a bare number would not say so.
  A *price* is never fetched — only the display rate is, and the table says which
  of the two a number is.
- **Your currency is a presentation, not a fact.** Vendors publish USD, so that
  is what is stored. The code is yours; the rate is the one number that can be
  checked against a published source, so it is read from the European Central
  Bank's daily reference table (no key, no account), cached for a day, and
  stamped with the day it was published. A rate you typed yourself wins, and is
  marked `typed` rather than `ecb`. With a code but no rate, the amounts stay in
  USD — with the `$` still on them — and the table says why. `handoff currency`
  shows the rate (and `--refresh` asks again); `--usd` ignores the conversion for
  one look. `handoff init` offers the fetched rate in step 5, so pressing enter
  takes it.

`--tokens IN,OUT` prices one token count on one model, in and out and cache read
separately, and prints the price it used and the day it was typed. That is the
primitive the estimate and the tally will call, so there is one implementation of
"what did these tokens cost" rather than four.

## Quota

`/usage` in a worker CLI tells you what is left. `handoff quota` asks the same
question of every configured worker, in one table, without spending tokens:

```bash
handoff quota                      # bar, percentage left, reset countdown
handoff quota --json               # one object for scripts and the TUI
handoff quota --live               # ask the provider (the default)
handoff quota --local              # read only what is already on disk
handoff quota --cached             # answer from the cache, probe nothing
handoff quota --refresh            # ignore a cached reading
handoff quota --worker claude      # one worker
```

```text
WORKER   PROVIDER   ALLOWANCE                                  RESET             PACE             READING
claude   anthropic  #################### 100% left 5h          no reset time     -                just now · fresh
claude   anthropic  #-------------------    9% left weekly    resets in 1d15h   117% over        just now · fresh
codex    openai     ############--------   63% left 5h        resets in 12h35m  34% comfortable  just now · fresh
agy      google     -- no quota source                                            -                antigravity-usage is not installed; npm install -g …
vibe     mistral    ###################-  95% left vibe budget resets in 28d19h  -                just now · fresh · 143.12 usd left
copilot  github     #################### 100% left premium req resets in 27d3h  0% comfortable   just now · fresh

PACE is the percentage of the window you would have used when it resets,
if the average rate of that reading held to the end. Linear, measured from
the reading itself: a projection, not a forecast.
```

Three rules make the numbers trustworthy:

1. **A reading comes from a source that published it.** Each adapter either reads
   a file its CLI already wrote, or (with `--live`) asks the provider with the
   CLI's own credential. A worker that publishes nothing shows
   `no quota source` and a reason. There is no estimate, no interpolation and no
   zero standing in for "unknown".
   A probe may run a helper CLI to get there (agy's numbers come from
   `antigravity-usage`), and when that helper is missing the row says which
   command would install it — handoff never installs anything for you.
2. **Every reading says how old it is.** A percentage from three hours ago is
   labelled `3h ago · stale`. The reset countdown is recomputed from its own
   timestamp on every frame, so the clock keeps moving even when the reading
   does not.
3. **The one number that is arithmetic says so.** `PACE` is where the reading
   lands if its own rate holds: `used% × window ÷ elapsed`, with the elapsed time
   measured at the moment the reading was taken, not at "now" — a percentage from
   05:00 paired with the elapsed time at 09:00 would credit five hours of spend
   to two. It is a straight line through one reading, so it is a projection and
   never a forecast, and it prints `-` rather than a number when the arithmetic
   would be dishonest: no percentage, a window with no length (a prepaid
   balance), no reset time, a window that has rolled over, a reading older than
   its own window, or a reading from the first 5% of a window, where one burst
   is not yet a rate. The reason is in `--json` (`pace.reason`) and in the TUI's
   worker panel.

`PACE` bands, which are also the TUI's colours: under 85% **comfortable**
(green), 85–95% **tight**, 95–105% **on-time**, 105–125% **over**, above that
**well-over** (red). A row is coloured by its pace when there is one, because
"80% left" means two different things three quarters into a fixed window and two
hours into a weekly one. The TUI asks the terminal for 256 colours for this: it
draws green-yellow, yellow, orange and red there, and folds the five bands onto
green/yellow/red where only eight colours exist.

| worker | source | windows |
| --- | --- | --- |
| `codex` | its own rollout JSONL (`token_count` → `rate_limits`) | 5-hour + weekly, exact, offline |
| `claude` | OAuth `api.oauth/usage` under `--live`; otherwise the last `rate_limit_info` in its newest session files | 5-hour, weekly, monthly credits (when enabled) |
| `opencode` | OpenRouter's `api/v1/credits`, when its key is in opencode's auth store | prepaid credits, dollars, no reset |
| `agy` | `antigravity-usage quota --json`, once that helper is installed and logged in | plan credits and the tightest model, with resets — the helper's `n/a` is read as no usage remaining, so that model reads 0% left |
| `vibe` | `api.mistral.ai/v1/billing/budget` with the key Vibe already uses (`MISTRAL_API_KEY`, else `~/.vibe/.env`) | the plan's monthly budget in dollars, its reset, and a separate window for pay-as-you-go once that is spent |
| `copilot` | `api.github.com/copilot_internal/user` under `--live` (undocumented), with `COPILOT_GITHUB_TOKEN`, `GH_TOKEN`, `GITHUB_TOKEN` or the `gh` login | premium requests per month (and chat or completions when the plan meters them), with the reset date |

`agy` keeps its allowance to itself — it refreshes it over gRPC for its own
`/usage` screen and writes nothing to disk — so its numbers come from an optional
third-party CLI, which reads the same account from the IDE's local server or the
Cloud Code API:

```bash
npm install -g antigravity-usage      # the only optional dependency
antigravity-usage login               # once, unless Antigravity is running in your IDE
antigravity-usage quota --json        # what handoff reads
```

Handoff never runs `npm install` for you: without the helper the row says
`antigravity-usage is not installed; npm install -g antigravity-usage`, and once
it is installed but not logged in it repeats the helper's own sentence. Its
percentages are fractions (`0.246` = 24.6%), which is why the bar reads 24.6% used
of 5000 plan credits rather than 0.2%.

**These settings are per machine, not per repo** — an allowance belongs to the
worker's account, so the same claude subscription is the same 9% left in every
project. They live in one file, `~/.config/handoff/config.json` (or
`$XDG_CONFIG_HOME`), which needs no repository:

```bash
handoff config --user                        # show it
handoff config --user set quota.mode live     # the default
handoff config --user set quota.mode local    # never read a credential
handoff config --user set quota.ttl 120       # reuse a reading for two minutes
```

The same file holds every fact that is about the machine rather than the project,
and a repo's `.handoff.json` overrides any of them key by key:

| machine file (`config --user`) | repo file (`.handoff.json`) |
| --- | --- |
| `default_worker`, `workers.*` (command, default, models, effort, max_turns, max_price, enabled) | `forbidden`, `refuse_if_exists`, `allow_refuse_env` |
| `timeouts.*`, `continue.*`, `warnings.*`, `preflight.*` | `branch_prefix`, `worker_card` |
| `quota.*`, `credits.*` | `quota.*` and `workers.*` as deliberate overrides |

Only those keys may travel from the machine file: a stray `forbidden` there could
never silently protect every repository.

- `mode` — `live` (default) lets `adapter_quota_probe` ask the provider with the
  CLI's own stored credential: the token is read in-process, never printed and
  never written anywhere by handoff, and a failed probe is reported as a failure.
  `local` reads only what is already on disk, so no credential and no request.
  `handoff quota --local` / `--live` override it for one call, and
  `HANDOFF_QUOTA_MODE` / `HANDOFF_QUOTA_TTL` override it for one shell.
- `ttl` — how long a reading is reused before the next ask. A repaint inside the
  ttl costs nothing, so the TUI cannot become a request per second. Readings with
  no numbers (a gap, or a failed probe) expire after 15s so they cannot pin
  "no source" for a whole minute.
- The cache is one file for the machine (`~/.cache/handoff/quota.json`), because
  a second repo must not pay for a second probe.
- `status` and `doctor` read that cache and never spend a request (`quota
  --cached`): they are drawing a screen, not collecting data. One provider call
  can cost most of a second, and a repaint must not wait for it. `handoff quota`
  still probes, and the TUI refreshes the numbers on its own 30s timer.

Measured on a laptop, before and after that split: `handoff status` 2.4s → 0.2s,
`handoff doctor` 1.2s → 0.1s, and a keystroke in the TUI never blocks on a
subprocess at all.

### Credits: when a subscription has no meter

`/usage` inside a CLI tells you about a subscription because the CLI asks the
provider. Some plans publish that meter (`vibe` through Mistral's billing
endpoint, `opencode` through OpenRouter's credits, `claude` through its usage
endpoint) and there is nothing to configure. For a plan whose meter is not
published anywhere — an included monthly credit, a seat with no API at all —
handoff cannot invent the number. It can do three things instead, in order of
trust:

1. **Ask, when an adapter can.** Nothing to configure, and it beats a typed
   figure whenever both exist.
2. **Take the figure you enter**, stamped with the day you entered it — the
   copilot seat, an included monthly credit, anything the provider keeps to
   itself:
   ```bash
   handoff config --user set credits.mistral.monthly_usd 150   # the allowance
   handoff config --user set credits.mistral.used_usd 7        # where you are now
   handoff config --user set credits.mistral.reset_day 1       # cycle start
   handoff config --user set credits.mistral.note "student plan"
   ```
   The `used_usd` write stamps `used_at` automatically, and the row says *you
   entered this on 2026-12-03* rather than pretending it is live.
3. **Sum what handoff itself spent**, from a machine ledger every run appends to
   (`$XDG_STATE_HOME/handoff/spend.csv`, default `~/.local/state/handoff/`). That
   is a floor, not a meter, and the row says `handoff runs only`.

```text
worker    left                  %   window        resets in    reading
vibe      ███████████████████░  95%  vibe budget   28d 19h      just now · $143.12 left · $6.88 of $150.00
copilot   --------------------  n/a  -             -            1h ago · you entered this on 2026-12-03
```

A provider that does answer beats a figure you typed, and the row says which it
was: `mistral billing api` when the endpoint answered, *you entered this on …*
when it could not, `handoff runs only` when it is the ledger's floor.

`credits.<key>` is keyed by worker name *or* provider name (`vibe` or `mistral`),
so one account behind two CLIs is counted once; a worker key wins when both
exist. With no `monthly_usd` there is no bar, only what has been spent. The
whole block is machine-level, so `handoff config set credits...` in a repo is
refused — an allowance is a fact about your account, not about a project.

`handoff init` asks for it: which allowance each worker's plan carries, what has
been spent, and the reset day. That step is also where the optional
`antigravity-usage` helper gets offered, since it is the one quota source that
needs a second install. By hand it is the same command:

```bash
handoff config --user set credits.vibe.monthly_usd 25
handoff config --user set credits.vibe.used_usd 7      # stamped with today
handoff config --user set credits.vibe.reset_day 1
```

A repo may still override either key in its own `.handoff.json` — useful for a
shared checkout that must never probe — but that is the exception, not where the
setting belongs:

```json
{ "quota": { "mode": "local" } }
```

The same object is inside `handoff status --json` as `quota`, and the TUI's
Overview and Workers panel draw it: `mode`, `ttl`, and per worker `name`,
`available`, `source`, `observed_at`, `age_s`, `stale`, `reason` and `windows[]`
with `kind` (`rolling` | `monthly` | `prepaid`), `label`, `window_s`,
`used_percentage`, `remaining_percentage`, `resets_at`, `resets_in_s`, `limit`,
`used`, `remaining` and `unit`. Fields are appended, never renamed.
