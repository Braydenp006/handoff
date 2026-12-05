# Task: Add OpenCode free-usage tracking to the app

## Goal
Show how much of the OpenCode free-model daily quota has been used, estimate when it will run out, and show the exact reset time. This is a best-effort estimate, not an official meter.

## Critical facts — do not get these wrong
1. OpenCode does not expose a remaining-free-request counter. The official usage dialog (`/models` → Ctrl+U) and `GET /api/experimental/usage/limits` only cover OpenCode Go allowance and Console budgets. Free models are excluded.
2. The free daily quota is SHARED across all free models, not per-model. Evidence from the user's own history: `deepseek-v4.1-flash-free` hit `FreeUsageLimitError` at 22:05:45 UTC; at 22:07:01 they switched to `big-pickle` and got the same 429 with the same reset. Aggregate all free models into ONE bucket. Do not show separate quota bars per free model. Per-model limits are a Go/paid-budget concept.
3. The free quota resets daily at 00:15 UTC. In America/Toronto that is 7:15 PM EST / 8:15 PM EDT. The 429 response includes `retryAfterMs`; in the user's history every reset resolved to 00:15:28–29 UTC. Use 00:15 UTC as the default, but prefer `retryAfterMs` when a 429 is observed.
4. A "request" is a model turn, not a user prompt. Long tool-calling agent runs can consume dozens of requests from one prompt.

## Assumption
The app runs on the same machine/user account as OpenCode. A hosted app cannot access the local CLI or database; it would need a local companion/agent.

## Primary data source
Run:
  opencode stats --days 0 --models --json

Parse:
- `range.from` / `range.to`
- `steps` — today's total; closest local proxy for model turns, not guaranteed to equal the server's request count
- `models[]` — `model.id`, `model.providerID`, `steps`, `tokens`, `cost`
- `activity[]` — daily history when using `--days N`

Free models: `providerID === "opencode"` and `cost === 0` (cross-check the model catalog if possible; `big-pickle` is free but lacks a `-free` suffix). Only count entries with `steps > 0`.

For history:
  opencode stats --days 7 --models --json
Use `activity[]` for daily steps. Compute median/average daily steps and today's pace.

## Estimation logic
- `todaySteps` = sum of steps for free models today.
- `historicalDaily` = median of `activity[].steps` for the last 7–14 days.
- `burnRate` = todaySteps / hours since the current quota window started.
- `estimatedCap` = max observed `todaySteps` at past 429s, if available; otherwise a configurable conservative default. Never present it as exact.
- `remaining = max(0, estimatedCap - todaySteps)`.
- `eta = now + remaining / burnRate` (only if burnRate > 0).
- Show a range or confidence label ("likely", "rough estimate"), never a precise guarantee.

Important: `stats --days 0` starts at local midnight, but the quota window starts at 00:15 UTC. Either:
(a) accept the offset and label the estimate approximate, or
(b) for better accuracy, read `~/.local/share/opencode/opencode.db` (SQLite) and count `session_message` rows of type `assistant` with `time_created` in the current 00:15 UTC window, filtering free models. This is still local-only and not the server counter.
Recommend (a) for MVP, (b) as an enhancement.

## Reset time
- Compute the next 00:15 UTC occurrence.
- Display it in local time and as a countdown.
- If a 429 is available, parse `retryAfterMs` and use `errorTime + retryAfterMs` as the authoritative reset for that event.
- Make the 00:15 UTC default configurable; do not hardcode the timezone.

## UX
- One shared "OpenCode free usage (estimated)" card.
- Today's steps, estimated remaining %, estimated time to exhaustion, reset countdown.
- Per-model breakdown for information only (model, steps, tokens, cost $0).
- Clear "approximate / this device only" disclaimer.
- States: OpenCode not installed, no usage today, pace higher than usual, likely exhausted, limit hit (show exact reset).
- Never claim the exact number of requests left.

## Privacy
Query only aggregate counts and timestamps. Never read, store, or transmit session message text.

## Edge cases
- `opencode` not on PATH → graceful "OpenCode not detected".
- Older OpenCode version without `stats --json` → check version and degrade gracefully.
- JSON schema changes → validate fields and fail gracefully.
- Multiple devices/clients → local stats are incomplete; label "this device only".
- DST/timezone → compute UTC correctly; display local.
- Free model list changes → use cost 0 + provider, or a configurable list; don't rely only on `-free`.
- Cache the CLI result for 30–60s; run it async.

## Acceptance criteria
- Aggregates all free models into one bucket; no per-model quota bars.
- Shows reset countdown to next 00:15 UTC.
- Shows an explicitly approximate usage estimate and ETA.
- Uses `retryAfterMs` to correct the reset when a 429 is seen.
- Handles missing CLI/DB and older JSON gracefully.
- Includes tests for aggregation, timezone/reset math, and missing data.
