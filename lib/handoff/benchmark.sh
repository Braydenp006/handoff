#!/usr/bin/env bash
# benchmark.sh — `handoff benchmark`: one brief across workers and models
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# prune: the worktrees accumulate one per brief, and the work in them is
# uncommitted by default. Remove only what has been committed; anything with
# uncommitted changes is kept unless --force says otherwise.
# --- benchmark ---------------------------------------------------------------
# One brief, several workers and models: one comparable row per combination.
#
# The engine adds no second execution path. A sample is an ordinary run —
# `handoff <brief> --worker W --model M --branch ...` — so it inherits the
# worktree isolation, the guards, the acceptance command and the usage row. What
# the engine adds is bookkeeping: `.handoff/benchmarks/<id>/` with a manifest and
# one stored run object per sample, and one aggregation that both the sweep and
# `handoff benchmark show` render.
#
# Two rules carry over from the quota work. Cost is "n/a" unless the worker
# itself reported one, decided by reading the adapter's own JSON rather than
# trusting the zero the core fills in. And every sample is cross-checked against
# the usage row for its branch: the stored object is a claim, the run log is the
# record, and the table says so when they disagree.

# A branch-, file- and column-safe form of a free-text argument.
bench_slug() { # <text> [max length]
  local s max="${2:-24}"
  s="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9._-]+/-/g; s/^[-.]+//; s/[-.]+$//')"
  [[ -n "$s" ]] || s="bench"
  printf '%s' "${s:0:$max}"
}

# Record what one sample did in the manifest. Atomic, and additive: a sweep that
# dies half way still leaves a readable manifest, and `show` renders what
# finished instead of guessing the rest.
bench_update_run() { # <benchmark dir> <index> <patch object>
  local dir="$1" idx="$2" patch="$3"
  if jq --argjson i "$idx" --argjson p "$patch" \
    '(.runs[] | select(.index == $i)) |= (. * $p)' \
    "$dir/manifest.json" >"$dir/manifest.json.tmp" 2>/dev/null; then
    mv "$dir/manifest.json.tmp" "$dir/manifest.json"
  else
    rm -f "$dir/manifest.json.tmp"
    printf 'warning: could not update %s/manifest.json\n' "$dir" >&2
  fi
}

# bench_doc <repo> <benchmark dir> -> the whole benchmark as one object.
#
# Savings is what the same brief cost claude in this same sweep, minus what a
# worker reported for it. Four conditions, and all four are the point:
#
#   1. A reported cost always wins. A side that reported a figure never consults
#      the price table, so a typed price can never overwrite a real bill.
#   2. A side with no reported cost is estimated, never invented: its median
#      tokens times the price `handoff prices` holds for its model, through
#      prices_estimate, which stays the only place a dollar comes from tokens. A
#      model nobody priced stays n/a with the row to fill named, and cache tokens
#      are left out when the row carries no cache_read price (the reason says so).
#   3. Only where the work compares. A worker that passed nothing is cheaper than
#      claude for the wrong reason, so a saving is claimed only when both sides
#      passed every sample they finished ($clean and $base_clean).
#   4. Never a projection. The figure is per sample, not "this month". An
#      estimated figure is printed with a ~, and a pair that mixes a bill with a
#      price reports no figure at all (mixed) rather than a sum that hides which
#      half was assumed.
#
# The manifest says what was asked; every number is recomputed here from the
# stored run objects, so a hand-edited manifest cannot inflate a result. Each
# sample is joined to its `usage.csv` row (by branch, which is unique per sample)
# as a second opinion, and cost is only reported where the worker reported it.
bench_doc() {
  local repo="$1" dir="$2"
  local manifest="$dir/manifest.json"
  [[ -f "$manifest" ]] || return 1
  local tmp entry rel branch cr rd ledger
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/handoff-bench.XXXXXX")" || return 1
  : >"$tmp/pairs.jsonl"
  : >"$tmp/branches"
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    rel="$(jq -r '.json // empty' <<<"$entry" 2>/dev/null || true)"
    branch="$(jq -r '.branch // empty' <<<"$entry" 2>/dev/null || true)"
    [[ -n "$branch" ]] && printf '%s\n' "$branch" >>"$tmp/branches"
    # Does the worker's own answer carry a cost? The core writes 0 into its JSON
    # either way, so the adapter's file is the only place that knows.
    cr="null"
    if [[ -n "$branch" ]]; then
      rd="$repo/.handoff/runs/${branch//\//_}"
      if [[ -f "$rd/last-run.json" ]]; then
        cr="$(jq 'has("cost_usd")' "$rd/last-run.json" 2>/dev/null || printf 'null')"
        # An empty file (a worker that died before printing) is not an answer.
        if [[ "$cr" != "true" && "$cr" != "false" ]]; then cr="null"; fi
      fi
    fi
    if [[ -n "$rel" && -f "$dir/$rel" ]] &&
      jq -c --argjson e "$entry" --argjson cr "$cr" \
        '{entry: $e, result: ., cost_reported: $cr}' "$dir/$rel" 2>/dev/null >>"$tmp/pairs.jsonl"; then
      :
    else
      jq -cn --argjson e "$entry" --argjson cr "$cr" \
        '{entry: $e, result: null, cost_reported: $cr}' >>"$tmp/pairs.jsonl"
    fi
  done < <(jq -c '.runs[]?' "$manifest" 2>/dev/null || true)

  # The ledger half: one row per sample branch, with the verdict it recorded.
  : >"$tmp/ledger.tsv"
  if [[ -s "$tmp/branches" && -f "$repo/.handoff/usage.csv" ]]; then
    ledger="$(sort -u "$tmp/branches" | paste -sd'|')"
    awk -F, -v branches="$ledger" '
      BEGIN { n = split(branches, b, "|"); for (i = 1; i <= n; i++) want[b[i]] = 1 }
      NR == 1 { for (i = 1; i <= NF; i++) { if ($i == "branch") c = i; if ($i == "acceptance") a = i } next }
      c && ($c in want) { printf "%s\t%s\n", $c, (a ? $a : "") }
    ' "$repo/.handoff/usage.csv" >"$tmp/ledger.tsv" 2>/dev/null || : >"$tmp/ledger.tsv"
  fi

  local rc=0
  local doc1
  doc1="$(jq -s --slurpfile m "$manifest" --rawfile ledger "$tmp/ledger.tsv" '
    def median: sort as $s | ($s | length) as $n
      | if $n == 0 then null
        elif ($n % 2) == 1 then $s[(($n - 1) / 2) | floor]
        else (($s[$n / 2 - 1] + $s[$n / 2]) / 2) end;
    def round1: if . == null then null else (((. * 10) | round) / 10) end;

    ($ledger | split("\n") | map(select(length > 0) | split("\t")
      | {branch: .[0], acceptance: (.[1] // "")})) as $csv
    | ($m[0]) as $man
    | (map(
        .entry as $e | (.result // {}) as $r
        | ($csv | map(select(.branch == $e.branch))) as $rows
        | {
            index: $e.index, worker: $e.worker,
            model: ($e.model // $e.effective_model // $r.model_requested // "default"),
            sample: $e.sample, branch: $e.branch,
            status: ($e.status // "pending"),
            exit_code: ($e.exit_code // null), verdict: ($r.verdict // null),
            reason: ($r.reason // null), acceptance: ($r.acceptance.result // null),
            duration_s: ($r.duration_s // null), tokens: ($r.tokens // null),
            steps: ($r.steps // null), rounds: ($r.rounds // null),
            files_changed: ($r.files_changed // null),
            cost_usd: ($r.cost_usd // null), cost_reported: .cost_reported,
            model_requested: ($r.model_requested // null),
            # The model a price row would be keyed by: what actually ran, and the
            # requested name as the fallback for an adapter that reports neither.
            price_model: ([$r.model_used, $r.model_requested]
                          | map(select(. != null and . != "")) | .[0] // null),
            ledger: {rows: ($rows | length),
                     acceptance: ($rows[0].acceptance // null),
                     agrees: (if ($rows | length) == 0 then null
                              else (($rows[0].acceptance // "") | startswith("PASS"))
                                   == (($r.acceptance.result // "") | startswith("PASS")) end)}
          })) as $runs
    | ($runs | map(select(.cost_reported == true and .cost_usd != null) | .cost_usd)) as $costs
    # Every claude sample, not only the ones with a bill: a side that reported no
    # cost still has tokens, and its model, to be priced from.
    | ($runs | map(select(.worker == "claude"))) as $baseline_runs
    | ($baseline_runs | map(select(.cost_reported == true and .cost_usd != null) | .cost_usd)
       | median) as $base_cost
    | ($baseline_runs | map(select(.verdict != null)) | length) as $base_done
    | ($baseline_runs | map(select(.verdict == "OK")) | length) as $base_ok
    | ($base_done > 0 and $base_ok == $base_done) as $base_clean
    | ($baseline_runs | map(select(.tokens.input != null) | .tokens.input) | median) as $base_in
    | ($baseline_runs | map(select(.tokens.output != null) | .tokens.output) | median) as $base_out
    | ($baseline_runs | map(.tokens.cache_read // 0) | median) as $base_cache
    # The baseline model is what claude was asked for in this sweep; "default"
    # is the placeholder the core writes when nobody asked for a model, so it is
    # not a name a price row could carry.
    | ($baseline_runs | map(.model_requested)
       | map(select(. != null and . != "" and . != "default")) | .[0] // null)
      as $base_model_requested
    | {
        id: $man.id, brief: $man.brief, title: ($man.brief_title // ""),
        category: ($man.category // "general"),
        base: $man.base, started_at: $man.started_at, finished_at: $man.finished_at,
        repeat: ($man.repeat // 1), workers: ($man.workers // []), models: ($man.models // null),
        runs: $runs,
        combos: ($runs | group_by(.worker, .model) | map(
            . as $g
            | ($g | map(select(.verdict == "OK"))) as $ok
            | ($g | map(select(.verdict != null))) as $done
            | ($g | map(select(.cost_reported == true and .cost_usd != null) | .cost_usd)) as $c
            | {
                worker: $g[0].worker, model: $g[0].model,
                samples: ($g | length), finished: ($done | length), passed: ($ok | length),
                pass_rate: (if ($done | length) == 0 then null
                            else ((($ok | length) * 100 / ($done | length)) | round) end),
                median_duration_s: (($g | map(select(.duration_s != null) | .duration_s) | median) | round1),
                median_total_tokens: ($g | map(select(.tokens.total != null) | .tokens.total) | median),
                median_output_tokens: ($g | map(select(.tokens.output != null) | .tokens.output) | median),
                median_rounds: ($g | map(select(.rounds != null) | .rounds) | median),
                median_files: ($g | map(select(.files_changed != null) | .files_changed) | median),
                cost: (if ($c | length) == 0 then {known: false, usd: null, reported: 0}
                       else {known: true, usd: ($c | median), reported: ($c | length)} end),
                branches: ($g | map(.branch)),
                ledger_rows: ($g | map(.ledger.rows) | add),
                ledger_disagrees: ($g | map(select(.ledger.agrees == false)) | length),
                savings: (
                  ($g | map(select(.cost_reported == true and .cost_usd != null))
                     | map(.cost_usd) | median) as $my_cost
                  | {
                      measured_usd: $my_cost,
                      price_model: ($g | map(.price_model)
                                    | map(select(. != null)) | .[0] // null),
                      tokens: {
                        input: ($g | map(select(.tokens.input != null) | .tokens.input) | median),
                        output: ($g | map(select(.tokens.output != null) | .tokens.output) | median),
                        cache_read: ($g | map(.tokens.cache_read // 0) | median)
                      },
                      clean: (($done | length) > 0 and ($ok | length) == ($done | length)),
                      passed: ($ok | length), finished: ($done | length)
                    }
                )
              })),
        totals: {
          runs: ($runs | length),
          finished: ($runs | map(select(.verdict != null)) | length),
          passed: ($runs | map(select(.verdict == "OK")) | length),
          acceptance_failed: ($runs | map(select(.verdict != null and (.exit_code // 0) == 1)) | length),
          errors: ($runs | map(select(.verdict != null and .verdict != "OK"
                                     and (.exit_code // 0) != 1)) | length),
          cost: (if ($costs | length) == 0 then {known: false, usd: null}
                 else {known: true, usd: ($costs | add)} end),
          ledger_rows: ($runs | map(.ledger.rows) | add),
          ledger_disagrees: ($runs | map(select(.ledger.agrees == false)) | length)
        },
        baseline: {
          worker: "claude",
          samples: ($baseline_runs | length),
          cost_usd: $base_cost,
          model_requested: $base_model_requested,
          quality_ok: $base_clean,
          passed: $base_ok, finished: $base_done,
          tokens: {input: $base_in, output: $base_out, cache_read: $base_cache}
        }
      }
  ' "$tmp/pairs.jsonl")" || rc=$?

  # --- the price table, where a side reported nothing -------------------------
  # Measured always wins: an estimate is only asked for where the measured median
  # is null, and only for a model somebody priced. prices_estimate is the one
  # place tokens become dollars, so this file reads that answer and never grows a
  # second pricing function.
  local view base_model rate sym prices ests reqs key model tin tout tc row est cache_note
  local doc
  view="$repo/.handoff.json"
  [[ -f "$view" ]] || view=""
  base_model="$(jq -r '.baseline.model_requested // ""' <<<"$doc1" 2>/dev/null || true)"
  if [[ -z "$base_model" && -n "$view" ]]; then
    base_model="$(jq -r '(.workers.claude.default // .workers.claude.model // "")' \
      "$(cfg_merged "$view")" 2>/dev/null || true)"
  fi
  currency_state
  rate="$(currency_rate)"
  sym="$(money_symbol "$CUR_CODE")"
  prices="$(prices_doc 90 "$rate" "$sym" "$view")"
  ests='{}'
  reqs="$(
    jq -r --arg bm "$base_model" '
      select(.baseline.cost_usd == null and $bm != ""
             and .baseline.tokens.input != null)
      | ["baseline", $bm, .baseline.tokens.input, .baseline.tokens.output,
         (.baseline.tokens.cache_read // 0)] | @tsv' <<<"$doc1"
    jq -r '.combos[]
      | select(.worker != "claude" and .savings.measured_usd == null
               and .savings.price_model != null and .savings.tokens.input != null)
      | [.worker, .savings.price_model, .savings.tokens.input, .savings.tokens.output,
         (.savings.tokens.cache_read // 0)] | @tsv' <<<"$doc1"
  )"
  while IFS=$'\t' read -r key model tin tout tc; do
    [[ -n "${key:-}" && -n "${model:-}" ]] || continue
    row="$(jq -c --arg m "$model" 'map(select(.model == $m)) | .[0] // null' <<<"$prices")"
    # Cache tokens are only priced when the row carries a cache price: leaving
    # them in at an assumed price would be an invented figure.
    cache_note=false
    if [[ "${tc:-0}" != "0" ]] &&
      [[ "$(jq -r '.cache_read_usd == null' <<<"$row" 2>/dev/null)" == "true" ]]; then
      cache_note=true
      tc=0
    fi
    est="$(prices_estimate "$prices" "$model" "$tin" "$tout" "$tc" "$rate" "$sym" 2>/dev/null || true)"
    if [[ -z "$est" || "$est" == "null" ]]; then
      ests="$(jq -c --arg k "$key" --arg m "$model" \
        '. + {($k): {priced: false, model: $m}}' <<<"$ests")"
    else
      ests="$(jq -c --arg k "$key" --argjson e "$est" --argjson cn "$cache_note" \
        '. + {($k): {priced: true, model: $e.model, usd: $e.usd, as_of: $e.as_of,
                     cache_unpriced: $cn}}' <<<"$ests")"
    fi
  done <<<"$reqs"

  # The figures themselves: measured where both sides hold a bill, estimated
  # where both sides hold a price, and no figure (mixed) where the two disagree —
  # a difference of a bill and a guess is neither.
  doc="$(jq -e --argjson est "$ests" --arg base_model "$base_model" '
    def note($e): if ($e.cache_unpriced // false) then ["cache unpriced"] else [] end;
    (if $base_model == "" then null else $base_model end) as $bm
    | ($est) as $E
    | . as $D
    | ($D.baseline) as $B
    | ($E.baseline // {priced: false, model: $bm}) as $be
    | ($B.cost_usd) as $base_measured
    | (if $base_measured != null then "measured"
       elif (($be.priced // false) and $be.usd != null) then "estimated"
       else null end) as $base_kind
    | (if $base_kind != null then ""
       elif $bm == null then
         "no claude model is configured: set workers.claude.default or add claude to --workers"
       elif $B.samples == 0 then
         "no claude sample in this sweep: add claude to --workers"
       else "no price for \($be.model // $bm): handoff prices shows the row to fill" end)
      as $base_why
    | (if $base_kind == "measured" then $base_measured
       elif $base_kind == "estimated" then $be.usd else null end) as $base_usd
    | .baseline = {
        worker: "claude",
        samples: $B.samples,
        model: ($be.model // $bm),
        cost_usd: $base_measured,
        estimated_usd: (if $base_kind == "estimated" then $be.usd else null end),
        basis: $base_kind,
        quality_ok: ($B.quality_ok // false),
        passed: ($B.passed // 0), finished: ($B.finished // 0),
        notes: (if $base_kind == "estimated" then note($be) else [] end),
        reason: $base_why
      }
    | .combos |= map(
        . as $c
        | ($c.savings) as $s
        | ($E[$c.worker] // {priced: false, model: ($s.price_model // null)}) as $me
        | (if $s.measured_usd != null then "measured"
           elif (($me.priced // false) and $me.usd != null) then "estimated"
           else null end) as $my_kind
        | ($s.clean == true and ($B.quality_ok == true)) as $both_clean
        | (if $c.worker == "claude" then "claude is the baseline"
           elif $base_kind == null then $base_why
           elif $my_kind == null then
             (if $s.tokens.input == null then "this worker reported no tokens to price"
              else "no price for \($s.price_model // "its model"): handoff prices shows the row to fill" end)
           elif ($both_clean | not) then
             "quality differs: \($s.passed)/\($s.finished) passed here, \($B.passed)/\($B.finished) with claude"
           else null end) as $refuse
        | ($refuse == null) as $claim
        | ($claim and ((note($me) + note($be)) | length) > 0) as $cache_note
        | ($claim and $base_kind == "measured" and $my_kind == "measured") as $both_measured
        | ($claim and $base_kind == "estimated" and $my_kind == "estimated") as $both_estimated
        | (if $both_measured then ($base_measured - $s.measured_usd)
           elif $both_estimated then ($be.usd - $me.usd) else null end) as $usd
        | .savings = {
            baseline_usd: (if $claim then $base_usd else null end),
            measured_usd: (if $both_measured then $usd else null end),
            estimated_usd: (if $both_estimated then $usd else null end),
            usd: $usd,
            mixed: ($claim and $base_kind != $my_kind),
            estimated: ($claim and ($base_kind == "estimated" or $my_kind == "estimated")),
            priced_model: (if $my_kind == "estimated" then $me.model else null end),
            percent: (if $usd == null or ($base_usd // 0) <= 0 then null
                      else ((($usd / $base_usd) * 100) | round) end),
            notes: (if $cache_note then ["cache unpriced"] else [] end),
            reason: (if $refuse != null then $refuse
                     elif $cache_note then "cache unpriced" else "" end)
          }
      )
  ' <<<"$doc1")" || rc=$?
  [[ -n "$doc" ]] || doc="$doc1"

  printf '%s\n' "$doc"
  rm -rf "$tmp"
  return "$rc"
}

# One aggregation, two renderings: the sweep's tail and `handoff benchmark show`
# print the same table, so the two can never disagree.
bench_render() { # <doc>
  printf '%s' "$1" | jq -r '
    def pad($n): . as $s | if ($s | length) >= $n then $s[0:$n] else $s + (" " * ($n - ($s | length))) end;
    def lpad($n): . as $s | if ($s | length) >= $n then $s[0:$n] else (" " * ($n - ($s | length))) + $s end;
    def line($w; $m; $n; $pass; $med; $tok; $cost; $saved; $csv):
      "  " + ($w | pad(9)) + ($m | pad(24)) + ($n | lpad(3)) + ($pass | lpad(7))
      + ($med | lpad(9)) + ($tok | lpad(9)) + ($cost | lpad(10)) + ($saved | lpad(7))
      + "  " + $csv;
    def money: if . == null then "n/a" else (.*100|round) as $c
        | "$\(($c/100)|floor).\(($c%100) as $f | if $f < 10 then "0\($f)" else "\($f)" end)" end;
    # The amount without a sign, for the one column that prints its own.
    def bare: (.*100|round) as $c
        | (if $c < 0 then -$c else $c end) as $a
        | "\(($a/100)|floor).\(($a%100) as $f | if $f < 10 then "0\($f)" else "\($f)" end)";
    # A saving keeps its sign and its unavailability: cheaper is +, dearer is -,
    # and a number nobody published stays n/a rather than becoming 0.
    def signed:
      if . == null then "n/a"
      else (.*100|round) as $c
        | (if $c < 0 then -$c else $c end) as $a
        | (if $c > 0 then "+$" elif $c < 0 then "-$" else "$" end)
          + "\((($a/100)|floor)).\(($a%100) as $f | if $f < 10 then "0\($f)" else "\($f)" end)"
      end;

    "benchmark \(.id)",
    "  brief:   \(.brief)",
    "  category: \(.category)",
    "  base:    \(.base)   repeat: \(.repeat)   workers: \(.workers | join(", "))",
    "  ran:     \(.totals.finished)/\(.totals.runs) samples, \(.totals.passed) passed, "
      + "\(.totals.acceptance_failed) acceptance failed, \(.totals.errors) error(s)",
    "",
    line("worker"; "model"; "n"; "pass"; "median"; "tokens"; "cost"; "saved"; "ledger"),
    (.combos[] | line(.worker; .model; (.samples | tostring);
      "\(.passed)/\(.finished)\(if .finished < .samples then "*" else "" end)";
      (if .median_duration_s == null then "-" else "\(.median_duration_s)s" end);
      (if .median_total_tokens == null then "-" else "\(.median_total_tokens | floor)" end);
      (if .cost.known then (.cost.usd | money) else "n/a" end);
      (if .savings.reason == "claude is the baseline" then "base"
       elif .savings.usd == null then (if .savings.mixed then "mixed" else "n/a" end)
       elif .savings.estimated
       then "~" + (if .savings.usd < 0 then "-$" else "$" end) + (.savings.usd | bare)
       else (.savings.usd | signed) end);
      (if .ledger_rows == 0 then "no row" elif .ledger_disagrees > 0 then "DIFFERS" else "agrees" end))),
    "",
    "  tokens: median total per sample; cost: what the worker reported (n/a when",
    "  it reported none); ledger: the usage.csv row for the same branch, which must",
    "  agree with the stored result.",
    (if .baseline.cost_usd != null
     then "  baseline: claude reported " + (.baseline.cost_usd | money)
          + " per sample (" + (.baseline.samples | tostring) + " sample(s))"
     elif .baseline.estimated_usd != null
     then "  baseline: claude estimated ~$" + (.baseline.estimated_usd | bare)
          + " per sample from prices." + (.baseline.model // "?")
          + " (" + (.baseline.samples | tostring) + " sample(s))"
     else "  baseline: n/a - " + (.baseline.reason // "no claude baseline") end),
    "  saved:   that baseline minus this row, claimed only where both sides passed",
    "  every sample they finished. A side with no bill is estimated from the price",
    "  table and printed with a ~; a pair that mixes a bill with a price shows mixed.",
    (([.combos[] | select(.savings.usd == null) | .savings.reason
       | select(. != "" and . != "claude is the baseline")] | unique) as $why
     | if ($why | length) == 0 then empty
       else "  n/a because: " + ($why | join("; ")) end),
    # Which side was estimated, and which model priced it: an estimate is
    # arithmetic on a typed price, never a bill.
    (([ (if .baseline.estimated_usd != null
          then ["claude/" + (.baseline.model // "claude")] else [] end),
         (.combos[] | select(.savings.estimated)
          | "\(.worker)/\(.savings.priced_model // .model)") ] | flatten) as $est
     | ([ (.baseline.notes[]?),
          (.combos[] | select(.savings.estimated) | .savings.notes[]?) ] | unique) as $notes
     | if ($est | length) == 0 then empty
       else "  ! estimated: " + ($est | unique | join(", "))
            + " from typed prices, not from a bill (handoff prices edits them)"
            + (if ($notes | length) > 0
               then "; " + ($notes | join("; ")) + ", so cache tokens were left out"
               else "" end)
       end),
    (if (.combos | map(select(.finished < .samples)) | length) > 0
     then "  * an unfinished sample: the sweep stopped before it ran" else empty end),
    (if .totals.ledger_disagrees > 0
     then "  ! \(.totals.ledger_disagrees) sample(s) disagree with usage.csv; read the run log, not this table"
     else empty end),
    "  diff:    git -C .handoff/worktrees/<branch> diff   (one worktree per sample)"
  '
}

# list: the index. Manifests only, so it stays fast whatever the sweeps cost.
bench_list() { # <art dir> <json>
  local art="$1" json="$2" f entries
  entries=""
  for f in "$art"/benchmarks/*/manifest.json; do
    [[ -f "$f" ]] || continue
    entries+="$(jq -c '{id: (.id // "?"), title: (.brief_title // ""),
      started_at: (.started_at // ""), finished_at: (.finished_at // null),
      repeat: (.repeat // 1), workers: (.workers // []), models: (.models // null),
      runs: ((.runs // []) | length),
      passed: ((.runs // []) | map(select(.verdict == "OK")) | length),
      dir: (input_filename | sub("/manifest.json$"; ""))}' "$f" 2>/dev/null)"$'\n'
  done
  if [[ "$json" -eq 1 ]]; then
    printf '%s' "$entries" | jq -s '{benchmarks: (map(select(.id != null)) | sort_by(.started_at) | reverse)}'
    return 0
  fi
  if [[ -z "${entries//[[:space:]]/}" ]]; then
    printf 'no benchmarks yet: handoff benchmark <brief> --workers a,b\n'
    return 0
  fi
  printf '%s' "$entries" | jq -sr '
    (map(select(.id != null)) | sort_by(.started_at) | reverse)
    | if length == 0 then "no benchmarks yet: handoff benchmark <brief> --workers a,b"
      else ([["benchmark", "runs", "passed", "workers", "brief"]]
            + [.[] | [.id, (.runs | tostring), (.passed | tostring), (.workers | join(",")), .title]])
           | .[] | @tsv
      end
  ' | awk -F'\t' '{ printf "%-40s %5s %7s  %-16s %s\n", $1, $2, $3, $4, $5 }'
  return 0
}

bench_show() { # <repo> <art dir> <id or empty> <json>
  local repo="$1" art="$2" id="$3" json="$4" dir doc matches count
  if [[ -n "$id" ]]; then
    dir="$art/benchmarks/$id"
    if [[ ! -d "$dir" ]]; then
      matches="$(find "$art/benchmarks" -mindepth 1 -maxdepth 1 -type d -name "$id*" 2>/dev/null | sort | head -5 || true)"
      count="$(printf '%s\n' "$matches" | sed '/^$/d' | wc -l | tr -d ' ')"
      if [[ "$count" == "1" ]]; then
        dir="$matches"
      elif [[ "$count" == "0" ]]; then
        printf 'error: no benchmark %s\ntry:   handoff benchmark list\n' "$id" >&2
        return 3
      else
        printf 'error: %s is ambiguous; it matches:\n' "$id" >&2
        printf '  %s\n' "$(basename "$matches")" >&2
        return 3
      fi
    fi
  else
    dir="$(find "$art/benchmarks" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1 || true)"
    [[ -n "$dir" ]] || {
      printf 'no benchmarks yet: handoff benchmark <brief> --workers a,b\n' >&2
      return 3
    }
  fi
  doc="$(bench_doc "$repo" "$dir")" || {
    printf 'error: %s/manifest.json is missing or unreadable\n' "$dir" >&2
    return 3
  }
  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
  else
    bench_render "$doc"
    printf '  files:   %s\n' "${dir#"$repo"/}"
  fi
  return 0
}

# What the sweep passes through to every sample's run. Globals because
# bench_invoke is called from two places (the plan check and the sweep) and both
# must compose the same command.
BENCH_BRIEF=""
BENCH_ACCEPT=""
BENCH_TIMEOUT=""
BENCH_ACCEPT_TIMEOUT=""
# Which fixture difficulties a suite sweep runs: empty means all of them.
BENCH_DIFFICULTY=""

# The one place that composes a sample's command, so the pre-spend plan check,
# --dry-run and the sweep can never ask for different things.
bench_invoke() { # <repo> <worker> <model or ""> <branch> [extra args...]
  local repo="$1" w="$2" m="$3" branch="$4"
  shift 4
  local -a args=("$BENCH_BRIEF" --worker "$w" --branch "$branch" --json)
  if [[ -n "$m" ]]; then args+=(--model "$m"); fi
  if [[ -n "$BENCH_ACCEPT" ]]; then args+=(--accept "$BENCH_ACCEPT"); fi
  if [[ -n "$BENCH_TIMEOUT" ]]; then args+=(--timeout "$BENCH_TIMEOUT"); fi
  if [[ -n "$BENCH_ACCEPT_TIMEOUT" ]]; then args+=(--accept-timeout "$BENCH_ACCEPT_TIMEOUT"); fi
  args+=("$@")
  ( cd "$repo" && "$BIN_DIR/handoff" "${args[@]}" )
}

# The worker time a fixture of each tier gets at least, in seconds. The tiers
# above hard ask for a rewrite or a new algorithm, and a strong model took about
# 19 minutes on a deadly fixture, so the repo's everyday worker timeout (420s by
# default) would stop it before it is wrong or right. Easy to hard keep the
# repo's own timeout. A limit the repo already sets higher stays higher, and
# --timeout on the command line still wins over both.
bench_tier_floor() { # <difficulty> -> seconds, or nothing
  case "$1" in
  harder) printf '1200' ;;
  deadly) printf '2700' ;;
  impossible | deadliest | opus-killer | opus-killer-2) printf '3600' ;;
  esac
}

# Raise a sandbox config's worker timeouts, the repo-wide one and any per-model
# ones, to the tier's floor. The acceptance check gets 15 minutes at least too:
# these checks compare thousands of random cases against a reference.
bench_tier_timeouts() { # <difficulty> <config file>
  local floor tmp
  floor="$(bench_tier_floor "$1")"
  [[ -n "$floor" ]] || return 0
  tmp="$2.tmp"
  jq --argjson f "$floor" '
      # 0 is "no limit", which is already as forgiving as it gets.
      def atleast($n): if type == "number" and (. == 0 or . >= $n) then . else $n end;
      .timeouts = ((.timeouts // {})
        | .worker |= atleast($f)
        | .accept |= atleast(900)
        | if (.models | type) == "object" then .models |= map_values(atleast($f)) else . end)' \
    "$2" >"$tmp" && mv "$tmp" "$2"
}

# Where the shipped benchmark fixtures live: one dir per category, one per
# benchmark, each with brief.md, repo/, check.sh and meta.json.
bench_suites_dir() {
  printf '%s' "${HANDOFF_SUITES_DIR:-$SHARE_DIR/../test/benchmarks}"
}

# suites: the index of the shipped benchmarks, from their meta.json files only.
bench_suites_list() { # <json>
  local json="$1" suites f entries=""
  suites="$(bench_suites_dir)"
  local f
  for f in "$suites"/*/*/meta.json; do
    [[ -f "$f" ]] || continue
    entries+="$(jq -c 'if .category and .name
        then {category: .category, name: .name, difficulty: (.difficulty // null)}
        else empty end' "$f" 2>/dev/null)"$'\n'
  done
  if [[ "$json" -eq 1 ]]; then
    printf '%s' "$entries" | jq -s 'sort_by([.category, .name])'
    return 0
  fi
  if [[ -z "${entries//[[:space:]]/}" ]]; then
    printf 'no benchmark suites in %s\n' "$suites"
    return 0
  fi
  printf '%s' "$entries" | jq -sr 'sort_by([.category, .name])
    | .[] | "\(.category)/\(.name)\t\(.difficulty // "")"' \
    | awk -F'\t' '{ printf "%-24s %s\n", $1, $2 }'
  return 0
}

# have: how many samples one fixture already holds for a worker:model pair.
# A sweep writes its usage rows inside its own sandbox under XDG_STATE_HOME, so
# every run of a fixture counts — a failed sample is still a sample.
bench_have() { # <worker> <model> <category> <name>
  local worker="$1" model="$2" cat="$3" name="$4"
  local state="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites"
  local target="$worker:$model" f have=0
  for f in "$state"/*/"$cat-$name"/.handoff/usage.csv; do
    [[ -f "$f" ]] || continue
    have=$((have + $(awk -F, -v t="$target" 'NR > 1 && $3 == t { n++ }
      END { print n + 0 }' "$f")))
  done
  printf '%s\n' "$have"
}

# missing: how many more samples each fixture needs for one worker:model pair.
bench_missing() { # <worker> <model> <min> <json>
  local worker="$1" model="$2" min="$3" json="$4"
  local target="$worker:$model" cat name have need
  local entries="" lines=() fixtures=0 samples=0

  while IFS=$'\t' read -r cat name; do
    [[ -n "$cat" && -n "$name" ]] || continue
    have="$(bench_have "$worker" "$model" "$cat" "$name")"
    [[ "$have" -lt "$min" ]] || continue
    need=$((min - have))
    fixtures=$((fixtures + 1))
    samples=$((samples + need))
    entries+="$(jq -cn --arg f "$cat/$name" --argjson h "$have" --argjson n "$need" \
      '{fixture: $f, have: $h, need: $n}')"$'\n'
    lines+=("$(printf '%s/%s  have %s of %s  needs %s' \
      "$cat" "$name" "$have" "$min" "$need")")
  done < <(bench_suites_list 1 | jq -r '.[] | "\(.category)\t\(.name)"')

  if [[ "$json" -eq 1 ]]; then
    printf '%s' "$entries" | jq -s --arg worker "$worker" --arg model "$model" \
      --argjson min "$min" --argjson samples "$samples" \
      '{worker: $worker, model: $model, min: $min,
        fixtures: (sort_by(.fixture)), samples: $samples}'
    return 0
  fi
  if [[ "$fixtures" -eq 0 ]]; then
    printf 'nothing missing for %s\n' "$target"
    return 0
  fi
  printf '%s\n' "${lines[@]}"
  printf '%s fixture(s), %s sample(s) missing\n' "$fixtures" "$samples"
  return 0
}

# --suite: run every benchmark of one category (or all of them), each in its own
# throwaway repo under XDG_STATE_HOME. The samples themselves are ordinary
# benchmark sweeps in those repos, so the whole engine below applies unchanged.
bench_suite_run() { # <category|all> <workers_arg> <models_arg> <repeat> <dry> <json> <jobs> [missing] [min]
  local want="$1" workers_arg="$2" models_arg="$3" repeat="$4" dry="$5" json="$6"
  local jobs="${7:-1}" missing="${8:-0}" min="${9:-3}"
  local suites f cats="" entry
  suites="$(bench_suites_dir)"
  if [[ -d "$suites" ]]; then
    for f in "$suites"/*/; do
      [[ -d "$f" ]] || continue
      cats+="$(basename "$f")"$'\n'
    done
  fi
  local -a matches=()
  # `<category>/<name>` is one benchmark: the Run tab's `default briefs` runs a
  # single shipped brief, and a category is the wrong unit for that.
  if [[ "$want" == */* ]]; then
    local one_cat="${want%%/*}" one_name="${want#*/}"
    local one="$suites/$one_cat/$one_name"
    if [[ ! -f "$one/meta.json" ]]; then
      printf 'error: no such benchmark: %s\n' "$want" >&2
      printf 'try:   handoff briefs\n' >&2
      return 3
    fi
    matches+=("$one")
  elif [[ "$want" == "all" ]]; then
    for f in "$suites"/*/*/meta.json; do
      [[ -f "$f" ]] || continue
      matches+=("$(dirname "$f")")
    done
  else
    if [[ ! -d "$suites/$want" ]]; then
      printf 'error: unknown suite category: %s\n' "$want" >&2
      printf 'try:   handoff benchmark suites\n' >&2
      printf '       categories: %s\n' \
        "$(printf '%s' "$cats" | sed '/^$/d' | paste -sd' ')" >&2
      return 3
    fi
    for f in "$suites/$want"/*/meta.json; do
      [[ -f "$f" ]] || continue
      matches+=("$(dirname "$f")")
    done
  fi
  # --difficulty: keep only the fixtures whose meta.json asks for one of those
  # difficulties. Every later step (missing, totals, dry run, the sweep) reads
  # this filtered list, so the plan matches what would run.
  if [[ -n "${BENCH_DIFFICULTY:-}" ]]; then
    local -a keep=()
    local d
    for f in "${matches[@]}"; do
      d="$(jq -r '.difficulty // ""' "$f/meta.json" 2>/dev/null)"
      [[ -n "$d" && ",$BENCH_DIFFICULTY," == *",$d,"* ]] || continue
      keep+=("$f")
    done
    if [[ ${#keep[@]} -eq 0 ]]; then
      printf 'no %s benchmarks in %s\n' "$BENCH_DIFFICULTY" "$want"
      return 0
    fi
    matches=("${keep[@]}")
  fi

  if [[ ${#matches[@]} -eq 0 ]]; then
    printf 'no benchmark suites in %s\n' "$suites"
    return 0
  fi

  local -a names=() needs=()
  for f in "${matches[@]}"; do
    names+=("$(jq -r '"\(.category)/\(.name)"' "$f/meta.json" 2>/dev/null \
      || basename "$(dirname "$f")")")
  done

  # --missing: only the fixtures this one pair is still short of, each repeated
  # as often as it still needs. The counts come from the rows earlier sweeps
  # left in their sandboxes, so a second run of the same pair spends nothing.
  if [[ "$missing" -eq 1 ]]; then
    local -a keep=() keep_names=() keep_needs=()
    local i have need
    for i in "${!matches[@]}"; do
      f="${matches[$i]}"
      cat="$(jq -r '.category // ""' "$f/meta.json" 2>/dev/null)"
      name="$(jq -r '.name // ""' "$f/meta.json" 2>/dev/null)"
      have="$(bench_have "$workers_arg" "$models_arg" "$cat" "$name")"
      need=$((min - have))
      [[ "$need" -gt 0 ]] || continue
      keep+=("$f")
      keep_names+=("${names[$i]}")
      keep_needs+=("$need")
    done
    if [[ ${#keep[@]} -eq 0 ]]; then
      printf 'nothing missing for %s:%s\n' "$workers_arg" "$models_arg"
      return 0
    fi
    matches=("${keep[@]}")
    names=("${keep_names[@]}")
    needs=("${keep_needs[@]}")
  fi

  # How many runs a real sweep makes: --dry-run prints it, and suite.running
  # carries it so a reader can show progress against it.
  local nw=1 nm=1 w m list total
  if [[ -n "$workers_arg" ]]; then
    nw=0
    IFS=, read -r -a list <<<"$workers_arg"
    for w in "${list[@]}"; do
      [[ -n "${w//[[:space:]]/}" ]] && nw=$((nw + 1))
    done
  fi
  if [[ -n "$models_arg" ]]; then
    nm=0
    IFS=, read -r -a list <<<"$models_arg"
    for m in "${list[@]}"; do
      [[ -n "${m//[[:space:]]/}" ]] && nm=$((nm + 1))
    done
  fi
  if [[ "$missing" -eq 1 ]]; then
    total=0
    for m in "${needs[@]}"; do total=$((total + m)); done
  else
    total=$(( ${#matches[@]} * nw * nm * repeat ))
  fi

  if [[ "$dry" -eq 1 ]]; then
    local doc
    doc="$(jq -cn --arg suite "$want" --argjson benchmarks \
      "$(printf '%s\n' "${names[@]}" | jq -Rn '[inputs]')" \
      --argjson runs "$total" \
      --argjson repeat "$repeat" \
      --argjson jobs "$jobs" \
      '{dry_run: true, suite: $suite, benchmarks: $benchmarks,
        repeat: $repeat, runs: $runs, jobs: $jobs}')"
    if [[ "$json" -eq 1 ]]; then
      printf '%s\n' "$doc"
    else
      printf '%s' "$doc" | jq -r --arg difficulty "${BENCH_DIFFICULTY:-}" '
        "suite \(.suite)   (dry run: nothing is spent)",
        ("  \(.benchmarks | length) benchmark(s), \(.runs) run(s), repeat: \(.repeat)"),
        ("  jobs: \(.jobs)" +
          (if $difficulty != "" then "  difficulty: \($difficulty)" else "" end)),
        "",
        (.benchmarks[] | "  \(.)")'
    fi
    return 0
  fi

  command -v jq >/dev/null || {
    printf 'error: jq is required\n' >&2
    return 3
  }

  local id base started root dest cat name abs rc worst=0 line
  # Two core processes can start in the same second: `--jobs` and the TUI's one
  # process per pair both do it. A second-granularity id gave them the same
  # directory, so their copies and `git init`s raced and both suites were
  # corrupt ("cannot copy ... pre-push.sample"). The pid keeps the id unique
  # and still sorts by time.
  id="suite-$(date -u +%Y%m%dT%H%M%SZ)-$$"
  base="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites/$id"
  mkdir -p "$base" || return 3
  # A sweep in flight says so: the TUI and `handoff wait` read this file to tell
  # a running sweep from one that ended, and to show progress against `total`.
  # It goes when the function returns by any path, so a finished sweep leaves
  # nothing behind; a killed one keeps the file, and the reader checks the pid.
  jq -n --argjson pid "$$" --argjson total "$total" \
    --argjson started "$(date +%s)" --arg suite "$want" \
    '{pid: $pid, total: $total, started: $started, suite: $suite}' \
    >"$base/suite.running"
  # The fixtures' private copies (check.sh, solution.patch) live outside the
  # suites dir, so a worker listing its sandbox's parent never sees them.
  local private
  private="$(mktemp -d "${TMPDIR:-/tmp}/handoff-grader.XXXXXXXX")" || return 3
  trap "rm -f \"$base/suite.running\"; rm -rf \"$private\"" RETURN
  started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  # The handoff config the throwaway repos inherit: the repo the command runs
  # from, when there is one.
  root="$(git rev-parse --show-toplevel 2>/dev/null || true)"

  local -a inner=() done_names=() pids=()
  local rep n=0 accept_cmd=""
  for f in "${matches[@]}"; do
    cat="$(jq -r '.category // ""' "$f/meta.json" 2>/dev/null)"
    name="$(jq -r '.name // ""' "$f/meta.json" 2>/dev/null)"
    # --missing repeats a fixture as often as it still needs, not $repeat.
    rep="$repeat"
    if [[ "$missing" -eq 1 ]]; then rep="${needs[$n]}"; fi
    n=$((n + 1))
    dest="$base/$cat-$name"
    if [[ ! -d "$f/repo" || ! -f "$f/brief.md" ]]; then
      printf 'error: %s has no repo/ or brief.md\n' "$f" >&2
      worst=3
      continue
    fi
    mkdir -p "$dest"
    cp -R "$f/repo/." "$dest/"
    # Bytecode from a worker's test run is not its work: keep it out of files_changed.
    printf '.handoff/\n__pycache__/\n' >>"$dest/.gitignore"
    git -C "$dest" init -q
    git -C "$dest" add -A
    git -C "$dest" -c user.name=handoff -c user.email=handoff@localhost \
      commit -qm "benchmark $cat/$name"
    if [[ -n "$root" && -f "$root/.handoff.json" ]]; then
      jq '{forbidden: [".handoff.json"], timeouts: .timeouts, workers: .workers}' \
        "$root/.handoff.json" >"$dest/.handoff.json"
    else
      jq -cn '{forbidden: [".handoff.json"]}' >"$dest/.handoff.json"
    fi
    bench_tier_timeouts "$(jq -r '.difficulty // ""' "$f/meta.json" 2>/dev/null)" \
      "$dest/.handoff.json"
    mkdir -p "$dest/.handoff"
    # The grader stays out of the worker's sight: the brief used to carry the
    # fixture's real path, and next to check.sh sit solution.patch and the
    # check's other inputs. The fixture is copied to a private dir the brief
    # never names, and the real check reaches the run as --accept.
    abs="$private/$cat-$name"
    mkdir -p "$abs"
    cp -R "$f/." "$abs/"
    accept_cmd="$(grep -m1 '^Acceptance:' "$f/brief.md" |
      sed -E 's/^Acceptance:[[:space:]]*//; s/`//g')"
    accept_cmd="${accept_cmd//\{\{BENCH\}\}/$abs}"
    while IFS= read -r line; do
      if [[ "$line" == Acceptance:* ]]; then
        printf '%s\n' "Acceptance: the benchmark runs its own hidden check after you finish; run the repo's own tests if you want a signal"
      else
        line="${line//\{\{BENCH\}\}\/check.sh/the benchmark\'s hidden check}"
        printf '%s\n' "${line//\{\{BENCH\}\}/(hidden)}"
      fi
    done <"$f/brief.md" >"$dest/.handoff/brief.md"

    # Each run is told where the check is and what it hashed to now: the
    # sandbox hides it from the worker, and a run whose check changed fails.
    inner=(env "HANDOFF_GRADER_DIR=$abs" "HANDOFF_GRADER_SHA=$(grader_hash "$abs")"
      "$BIN_DIR/handoff" benchmark .handoff/brief.md --repeat "$rep")
    # A --accept the user typed still wins over the fixture's own check.
    if [[ -z "$BENCH_ACCEPT" && -n "$accept_cmd" ]]; then
      inner+=(--accept "$accept_cmd")
    fi
    if [[ -n "$workers_arg" ]]; then inner+=(--workers "$workers_arg"); fi
    if [[ -n "$models_arg" ]]; then inner+=(--models "$models_arg"); fi
    if [[ "$jobs" -eq 1 ]]; then
      printf '%s/%s\n' "$cat" "$name"
      set +e
      ( cd "$dest" && "${inner[@]}" )
      rc=$?
      set -e
      [[ "$rc" -eq 0 ]] || { [[ "$worst" -eq 0 ]] && worst="$rc"; }
      ( cd "$dest" && "$BIN_DIR/handoff" benchmark show ) || true
    else
      # The sweep runs in its own subshell, quietly: nothing prints until every
      # sweep has finished, so two runs of the same suite stay comparable.
      # `set -e` is inherited by the subshell: without the +e the sweep's own
      # failure would end it before the code is written, and a missing code
      # would read as a pass.
      (
        cd "$dest" || exit 2
        set +e
        "${inner[@]}" >"$dest/run.log" 2>&1
        rc=$?
        set -e
        printf '%s\n' "$rc" >"$dest/rc"
      ) &
      pids+=("$!")
      if [[ ${#pids[@]} -ge "$jobs" ]]; then
        wait "${pids[@]}" || true
        pids=()
      fi
    fi
    done_names+=("$cat/$name")
  done

  if [[ "$jobs" -gt 1 ]]; then
    if [[ ${#pids[@]} -gt 0 ]]; then
      wait "${pids[@]}" || true
      pids=()
    fi
    # Report in the order the fixtures were matched.
    local i
    for i in "${!matches[@]}"; do
      f="${matches[$i]}"
      cat="$(jq -r '.category // ""' "$f/meta.json" 2>/dev/null)"
      name="$(jq -r '.name // ""' "$f/meta.json" 2>/dev/null)"
      dest="$base/$cat-$name"
      [[ -d "$dest" ]] || continue
      printf '%s/%s\n' "$cat" "$name"
      if [[ -f "$dest/run.log" ]]; then
        while IFS= read -r line; do printf '  %s\n' "$line"; done <"$dest/run.log"
      fi
      rc=0
      [[ -f "$dest/rc" ]] && rc="$(<"$dest/rc")"
      [[ "$rc" =~ ^[0-9]+$ ]] || rc=2
      # A sweep that died without writing its code is a setup failure, never a
      # pass: the whole point of the code is that a failing sample shows up.
      [[ -f "$dest/rc" ]] || rc=2
      [[ "$rc" -eq 0 ]] || { [[ "$worst" -eq 0 ]] && worst="$rc"; }
      ( cd "$dest" && "$BIN_DIR/handoff" benchmark show ) || true
    done
  fi

  jq -n --arg id "$id" --arg suite "$want" \
    --argjson benchmarks "$(printf '%s\n' "${done_names[@]}" | jq -Rn '[inputs]')" \
    --argjson workers "$(if [[ -n "$workers_arg" ]]; then
      printf '%s\n' "$workers_arg" | tr ',' '\n' | jq -Rn '[inputs | select(length > 0)]'
    else printf '[]'; fi)" \
    --argjson models "$(if [[ -n "$models_arg" ]]; then
      printf '%s\n' "$models_arg" | tr ',' '\n' | jq -Rn '[inputs | select(length > 0)]'
    else printf 'null'; fi)" \
    --argjson repeat "$repeat" --arg started "$started" \
    --arg finished "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{id: $id, suite: $suite, benchmarks: $benchmarks, workers: $workers,
      models: $models, repeat: $repeat, started_at: $started,
      finished_at: $finished}' >"$base/suite.json"
  return "$worst"
}

# bench_validate: every benchmark's own check, without a model.
#
# The check the plan asks for and `test/cases/400-benchmark-suites.sh` makes on
# every run: a fixture whose check already passes proves nothing, and a solution
# whose check still fails means the benchmark is broken, not the worker. No
# worker is asked and nothing is spent.
bench_validate() { # <all|category|category/name> <json>
  local want="$1" json="${2:-0}" suites f cat name work log rc reason
  local -a matches=()
  suites="$(bench_suites_dir)"
  if [[ "$want" == */* ]]; then
    # One benchmark is named by its id, so a typo must be a setup error rather
    # than a fixture that reads as broken.
    if [[ -f "$suites/${want%%/*}/${want#*/}/meta.json" ]]; then
      matches+=("$suites/${want%%/*}/${want#*/}")
    fi
  elif [[ "$want" == "all" ]]; then
    for f in "$suites"/*/*/meta.json; do
      [[ -f "$f" ]] && matches+=("$(dirname "$f")")
    done
  else
    for f in "$suites/$want"/*/meta.json; do
      [[ -f "$f" ]] && matches+=("$(dirname "$f")")
    done
  fi
  [[ ${#matches[@]} -gt 0 ]] || {
    printf 'error: no benchmark matches: %s\n' "$want" >&2
    printf 'try:   handoff briefs\n' >&2
    return 3
  }
  command -v jq >/dev/null || {
    printf 'error: jq is required\n' >&2
    return 3
  }

  local -a entries=()
  local passed=0
  for f in "${matches[@]}"; do
    cat="$(jq -r '.category // ""' "$f/meta.json" 2>/dev/null)"
    name="$(jq -r '.name // ""' "$f/meta.json" 2>/dev/null)"
    reason=""
    work="$(mktemp -d)" || return 3
    log="$work.log"
    if [[ ! -d "$f/repo" || ! -f "$f/check.sh" || ! -f "$f/solution.patch" ]]; then
      reason="the fixture needs repo/, check.sh and solution.patch"
    fi
    if [[ -z "$reason" ]]; then
      cp -a "$f/repo/." "$work/" 2>/dev/null
      ( cd "$work" && git init -q . && git add -A &&
        git -c core.hooksPath=/nonexistent -c user.name=handoff \
          -c user.email=handoff@localhost commit -qm "benchmark fixture" ) \
        >"$log" 2>&1 || reason="the fixture repo could not be committed"
    fi
    if [[ -z "$reason" ]]; then
      # A failing check is the expected result here, so it must not trip `set -e`
      # before its code is read: `|| rc=$?` keeps the code and the script alive.
      rc=0
      ( cd "$work" && bash "$f/check.sh" ) >"$log" 2>&1 || rc=$?
      [[ "$rc" -ne 0 ]] || reason="check.sh passes before solution.patch is applied"
    fi
    if [[ -z "$reason" ]]; then
      ( cd "$work" && git apply "$f/solution.patch" ) >"$log" 2>&1 ||
        reason="solution.patch does not apply to the fixture"
    fi
    if [[ -z "$reason" ]]; then
      rc=0
      ( cd "$work" && bash "$f/check.sh" ) >"$log" 2>&1 || rc=$?
      [[ "$rc" -eq 0 ]] || reason="check.sh still fails after solution.patch"
    fi
    [[ -n "$reason" ]] || passed=$((passed + 1))
    entries+=("$(jq -nc --arg id "$cat/$name" --arg r "$reason" \
      --arg log "$(tail -n 5 "$log" 2>/dev/null)" '
      {id: $id, ok: ($r == ""), reason: (if $r == "" then null else $r end),
       log: (if $r == "" then null else $log end)}')")
    rm -rf "$work" "$log"
  done

  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "${entries[@]}" | jq -s \
      --argjson n "${#matches[@]}" --argjson p "$passed" \
      '{checked: $n, passed: $p, benchmarks: .}'
    [[ "$passed" -eq "${#matches[@]}" ]] || return 1
    return 0
  fi
  printf 'validate %s benchmark(s)   (no model is asked; nothing is spent)\n' \
    "${#matches[@]}"
  printf '%s\n' "${entries[@]}" | jq -r '
    "  " + (if .ok then "ok  " else "FAIL" end) + "  " + .id
    + (if .ok then "   fails before its solution, passes after"
       else "   " + .reason end)'
  [[ "$passed" -eq "${#matches[@]}" ]] || return 1
  return 0
}

# Every process below a pid: children, grandchildren, and so on, one per line.
#
# A sweep cannot be stopped by signalling its process group. Its samples run
# under `timeout`, which moves itself into a process group of its own, so a group
# kill leaves every sample's worker running. The parent→child tree is the honest
# walk.
bench_descendants() { # <pid> -> descendant pids, one per line
  ps -eo pid=,ppid= |
    awk -v root="$1" '
      { kids[$2] = kids[$2] " " $1 }
      END {
        queue = root
        while (queue != "") {
          nextq = ""
          split(queue, cur, " ")
          for (i in cur) {
            n = split(kids[cur[i]], ch, " ")
            for (j = 1; j <= n; j++) {
              if (ch[j] == "" || seen[ch[j]]++) continue
              print ch[j]
              nextq = nextq " " ch[j]
            }
          }
          queue = nextq
        }
      }'
}

# Stop a running sweep and every process under it.
#
#   handoff benchmark stop [<id>|<pid>]
#
# A sweep in flight says so with <state>/handoff/suites/<id>/suite.running, and
# removes it when it returns. A sweep that was killed keeps the file, so the pid
# in it decides: a marker whose pid is gone, or whose pid is not a benchmark
# process, is stale and only removed. A live one is stopped from its descendants
# up, so a sample's worker dies with the sample.
bench_stop() { # [<id>|<pid>]
  local target="${1:-}"
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites"
  local marker id pid cmd list p count alive waited live
  local -a selected=()

  for marker in "$dir"/*/suite.running; do
    if [[ ! -f "$marker" ]]; then continue; fi
    id="$(basename "$(dirname "$marker")")"
    if [[ -z "$target" ]]; then
      selected+=("$marker")
    elif [[ "$target" =~ ^[0-9]+$ ]]; then
      pid="$(jq -r '.pid // 0' "$marker" 2>/dev/null || printf '0')"
      if [[ "$pid" == "$target" ]]; then selected+=("$marker"); fi
    else
      if [[ "$id" == "$target" ]]; then selected+=("$marker"); fi
    fi
  done

  if [[ ${#selected[@]} -eq 0 ]]; then
    if [[ -n "$target" ]]; then
      printf 'error: no running sweep: %s\n' "$target" >&2
      return 1
    fi
    # The common answer, and not an error: nothing was asked to stop.
    printf 'no sweep is running\n'
    return 0
  fi

  for marker in "${selected[@]}"; do
    id="$(basename "$(dirname "$marker")")"
    pid="$(jq -r '.pid // 0' "$marker" 2>/dev/null || printf '0')"
    live=0
    if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
      cmd="$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null || true)"
      # Both words as whole arguments: a reused pid that merely mentions one
      # (an editor on benchmark.sh) is not a sweep.
      if [[ " $cmd " == *handoff* && " $cmd " == *" benchmark "* ]]; then live=1; fi
    fi
    if [[ "$live" -eq 0 ]]; then
      rm -f "$marker"
      printf 'stale %s: removed its marker\n' "$id"
      continue
    fi

    list="$(bench_descendants "$pid" | tr '\n' ' ')"
    list="$pid${list:+ $list}"
    count=0
    for p in $list; do
      count=$((count + 1))
      kill -TERM "$p" 2>/dev/null || true
    done
    waited=0
    while [[ "$waited" -lt 25 ]]; do
      alive=0
      for p in $list; do
        if kill -0 "$p" 2>/dev/null; then alive=1; fi
      done
      if [[ "$alive" -eq 0 ]]; then break; fi
      sleep 0.2
      waited=$((waited + 1))
    done
    for p in $list; do
      if kill -0 "$p" 2>/dev/null; then kill -KILL "$p" 2>/dev/null || true; fi
    done
    rm -f "$marker"
    printf 'stopped %s (%s process(es))\n' "$id" "$count"
  done
  return 0
}

# benchmark: one brief across several workers and models.
#
#   handoff benchmark <brief> [--workers a,b] [--models x,y] [--repeat N]
#   handoff benchmark list [--json]
#   handoff benchmark show [<id>] [--json]
#   handoff benchmark suites [--json]
#   handoff benchmark stop [<id>|<pid>]
#   handoff benchmark --suite <category|all> [--workers a,b] [--models x,y]
#       [--repeat N] [--difficulty easy,medium,hard,harder,deadly,impossible,deadliest,opus-killer] [--dry-run]
#
# Nothing here decides whether a sample passed: the core's own verdict is the
# answer, and its exit code is what the sweep reports. A sweep exits 0 when every
# sample passed, 4 if any touched a forbidden path, 2 if any failed for a worker
# or setup reason, and 1 if the work was produced but acceptance failed — the
# same precedence a single run uses.
cmd_benchmark() {
  local action="run" json=0 dry=0 workers_arg="" models_arg="" repeat=1
  local brief="" id="" suite="" repeat_given=0 jobs=1 min=3 missing=0

  case "${1:-}" in
  list | show | suites | validate | try | missing | stop)
    action="$1"
    shift
    ;;
  help | --help | -h)
    usage
    return 0
    ;;
  esac

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --dry-run)
      dry=1
      shift
      ;;
    --workers)
      workers_arg="${2:?--workers needs a comma-separated list}"
      shift 2
      ;;
    --models)
      models_arg="${2:?--models needs a comma-separated list}"
      shift 2
      ;;
    --repeat)
      repeat="${2:?--repeat needs a number}"
      repeat_given=1
      shift 2
      ;;
    --jobs)
      jobs="${2:?--jobs needs a number}"
      shift 2
      ;;
    --missing)
      missing=1
      shift
      ;;
    --min)
      min="${2:?--min needs a number}"
      shift 2
      ;;
    --suite)
      suite="${2:?--suite needs a category or all}"
      shift 2
      ;;
    --accept)
      BENCH_ACCEPT="${2:?--accept needs a command}"
      shift 2
      ;;
    --timeout)
      BENCH_TIMEOUT="${2:?--timeout needs seconds}"
      shift 2
      ;;
    --difficulty)
      BENCH_DIFFICULTY="${2:?--difficulty needs easy, medium, hard, harder, deadly, impossible, deadliest or opus-killer}"
      shift 2
      ;;
    --accept-timeout)
      BENCH_ACCEPT_TIMEOUT="${2:?--accept-timeout needs seconds}"
      shift 2
      ;;
    -h | --help)
      usage
      return 0
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    *)
      if [[ "$action" == "show" ]]; then
        id="$1"
      else
        brief="$1"
      fi
      shift
      ;;
    esac
  done

  # Stopping a sweep needs neither a repo nor a brief: the argument that would
  # otherwise be the brief is the sweep's id, or the pid it wrote to its marker.
  if [[ "$action" == "stop" ]]; then
    bench_stop "$brief"
    return $?
  fi

  # --difficulty is a list of easy, medium, hard, harder, deadly, impossible, deadliest or opus-killer: anything
  # else would filter every fixture out and look like an empty suite.
  if [[ -n "${BENCH_DIFFICULTY:-}" ]]; then
    local -a diffs=()
    local d norm=""
    IFS=, read -r -a diffs <<<"$BENCH_DIFFICULTY"
    for d in "${diffs[@]}"; do
      d="${d//[[:space:]]/}"
      case "$d" in
      easy | medium | hard | harder | deadly | impossible | deadliest | opus-killer) ;;
      *)
        printf 'error: --difficulty takes easy, medium, hard, harder, deadly, impossible, deadliest or opus-killer (comma separated)\n' >&2
        return 3
        ;;
      esac
      norm+="${norm:+,}$d"
    done
    BENCH_DIFFICULTY="$norm"
  fi

  [[ "$repeat" =~ ^[1-9][0-9]*$ ]] || {
    printf 'error: --repeat must be a whole number of at least 1\n' >&2
    return 3
  }
  [[ "$jobs" =~ ^[1-8]$ ]] || {
    printf 'error: --jobs takes a whole number 1..8\n' >&2
    return 3
  }
  [[ "$min" =~ ^[0-9]+$ ]] || {
    printf 'error: --min must be a whole number\n' >&2
    return 3
  }
  # --missing asks a question about one pair, so it belongs to one suite sweep
  # and refuses a list: "what is left for these two" has no list answer.
  if [[ "$missing" -eq 1 ]]; then
    [[ -n "$suite" ]] || {
      printf 'error: --missing needs --suite\n' >&2
      return 3
    }
    if [[ -z "$workers_arg" || -z "$models_arg" ||
      "$workers_arg" == *,* || "$models_arg" == *,* ]]; then
      printf 'error: --missing needs one --workers and one --models\n' >&2
      return 3
    fi
  fi
  [[ -z "$BENCH_TIMEOUT" || "$BENCH_TIMEOUT" =~ ^[0-9]+$ ]] || {
    printf 'error: --timeout must be a whole number of seconds\n' >&2
    return 3
  }
  [[ -z "$BENCH_ACCEPT_TIMEOUT" || "$BENCH_ACCEPT_TIMEOUT" =~ ^[0-9]+$ ]] || {
    printf 'error: --accept-timeout must be a whole number of seconds\n' >&2
    return 3
  }

  # The shipped suites: neither the index nor a suite sweep needs a brief or a
  # repo of the caller's own; every sample runs in a throwaway repo instead.
  if [[ "$action" == "suites" ]]; then
    bench_suites_list "$json"
    return $?
  fi
  if [[ "$action" == "validate" ]]; then
    bench_validate "${brief:-${suite:-all}}" "$json"
    return $?
  fi
  if [[ "$action" == "missing" ]]; then
    # One worker and one model: "what is this pair still short of" is the only
    # question this action answers, so a list here is an error.
    if [[ -z "$workers_arg" || -z "$models_arg" ||
      "$workers_arg" == *,* || "$models_arg" == *,* ]]; then
      printf 'error: missing needs one --workers and one --models\n' >&2
      return 3
    fi
    bench_missing "$workers_arg" "$models_arg" "$min" "$json"
    return $?
  fi
  if [[ "$action" == "try" ]]; then
    # One shipped brief through the ordinary run path, one sample by default:
    # this is what the Run tab's `default briefs` section calls.
    [[ -n "$brief" ]] || {
      printf 'error: benchmark try needs <category>/<name>; handoff briefs lists them
' >&2
      return 3
    }
    bench_suite_run "$brief" "$workers_arg" "$models_arg" "$repeat" "$dry" \
      "$json" "$jobs"
    return $?
  fi
  if [[ -n "$suite" ]]; then
    # A suite repeats by default: one sample of a fixture proves little.
    if [[ "$repeat_given" -eq 0 ]]; then repeat=3; fi
    bench_suite_run "$suite" "$workers_arg" "$models_arg" "$repeat" "$dry" "$json" \
      "$jobs" "$missing" "$min"
    return $?
  fi

  local repo art
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    printf 'error: not inside a git repository\n' >&2
    return 3
  }
  art="$repo/.handoff"

  case "$action" in
  list)
    bench_list "$art" "$json"
    return $?
    ;;
  show)
    bench_show "$repo" "$art" "$id" "$json"
    return $?
    ;;
  esac

  if [[ -z "$brief" ]]; then
    if [[ -f "$repo/.handoff/task.md" ]]; then
      brief="$repo/.handoff/task.md"
    else
      printf 'error: benchmark needs a brief: handoff benchmark <brief.md> [--workers a,b]\n' >&2
      return 3
    fi
  fi
  [[ -f "$brief" ]] || {
    printf 'error: brief not found: %s\n' "$brief" >&2
    return 3
  }
  BENCH_BRIEF="$(cd "$(dirname "$brief")" && pwd)/$(basename "$brief")"
  command -v jq >/dev/null || {
    printf 'error: jq is required\n' >&2
    return 3
  }
  local config="$repo/.handoff.json"
  [[ -f "$config" ]] || {
    printf 'error: %s is missing; run handoff init\n' "$config" >&2
    return 3
  }
  jq -e . "$config" >/dev/null 2>&1 || {
    printf 'error: %s is not valid JSON\n' "$config" >&2
    return 3
  }
  local cfg_read
  cfg_read="$(cfg_merged "$config")"
  mkdir -p "$art"
  if ! git -C "$repo" check-ignore -q .handoff/; then
    printf 'error: .handoff/ is not ignored by git; add it to .gitignore first\n' >&2
    return 3
  fi

  # Who runs. No --workers means the configured default, so a benchmark is never
  # a surprise sweep of every CLI on the machine.
  local -a workers=() models=() list=()
  local w m s f
  if [[ -n "$workers_arg" ]]; then
    IFS=, read -r -a list <<<"$workers_arg"
  else
    list=("$(jq -r '.default_worker // "agy"' "$cfg_read")")
  fi
  for w in "${list[@]}"; do
    w="${w//[[:space:]]/}"
    [[ -n "$w" ]] || continue
    if [[ " ${workers[*]-} " == *" $w "* ]]; then continue; fi
    workers+=("$w")
  done
  [[ ${#workers[@]} -gt 0 ]] || {
    printf 'error: no workers given: --workers a,b\n' >&2
    return 3
  }
  if [[ -n "$models_arg" ]]; then
    IFS=, read -r -a list <<<"$models_arg"
    for m in "${list[@]}"; do
      m="${m//[[:space:]]/}"
      [[ -n "$m" ]] || continue
      if [[ " ${models[*]-} " == *" $m "* ]]; then continue; fi
      models+=("$m")
    done
  fi

  local wdir="${HANDOFF_WORKERS_DIR:-$SHARE_DIR/workers}"
  for w in "${workers[@]}"; do
    [[ "$w" =~ ^[a-z0-9_-]+$ ]] || {
      printf 'error: invalid worker name: %s\n' "$w" >&2
      return 3
    }
    f="$wdir/$w.sh"
    if [[ ! -f "$f" && ! -f "$repo/.handoff/workers/$w.sh" ]]; then
      printf 'error: no adapter for --worker %s (looked for %s)\n' "$w" "$f" >&2
      printf '       available: %s\n' \
        "$(cd "$wdir" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')" >&2
      return 3
    fi
    if [[ "$(jq -r --arg w "$w" 'if .workers[$w].enabled == false then "no" else "yes" end' "$cfg_read")" == "no" ]]; then
      printf 'error: %s is disabled in %s\n' "$w" "$config" >&2
      printf '       handoff config enable %s    (or benchmark another worker)\n' "$w" >&2
      return 3
    fi
  done

  # The sweep's identity, and one branch per sample so every diff stays separate
  # and every sample gets its own usage row.
  local stamp slug prefix tag dir n entry idx=0 model_eff branch suffix title category
  stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  title="$(grep -m1 '^# Task:' "$BENCH_BRIEF" | sed -E 's/^# Task:[[:space:]]*//' || true)"
  # The kind of work this sweep is: comparing sweeps only makes sense within one
  # kind, so a brief may name it and a brief that does not is `general`.
  category="$(grep -m1 -i -E '^[[:space:]]*Category:' "$BENCH_BRIEF" \
    | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]+$//' \
    | tr '[:upper:]' '[:lower:]' || true)"
  [[ -n "$category" ]] || category="general"
  slug="$(bench_slug "$title" 40)"
  prefix="$(jq -r '.branch_prefix // "handoff/"' "$cfg_read")"
  [[ "$prefix" == */ ]] || prefix="$prefix/"
  id="$stamp-$slug"
  dir="$art/benchmarks/$id"
  n=1
  while [[ -e "$dir" ]]; do
    n=$((n + 1))
    id="$stamp-$slug-$n"
    dir="$art/benchmarks/$id"
  done
  tag="$(bench_slug "$id" 32)"

  local -a plan=()
  for w in "${workers[@]}"; do
    list=()
    if [[ ${#models[@]} -gt 0 ]]; then
      for m in "${models[@]}"; do
        list+=("$m")
      done
    else
      list=("")
    fi
    for m in "${list[@]}"; do
      if [[ -n "$m" ]]; then
        model_eff="$m"
      else
        model_eff="$(jq -r --arg w "$w" \
          '.workers[$w].default // .workers[$w].model // "default"' "$cfg_read")"
      fi
      for s in $(seq 1 "$repeat"); do
        idx=$((idx + 1))
        suffix=""
        if [[ "$repeat" -gt 1 ]]; then suffix="-r$s"; fi
        branch="${prefix}bench-${tag}-${w}-$(bench_slug "$model_eff" 24)${suffix}"
        plan+=("$idx"$'\x1f'"$w"$'\x1f'"$m"$'\x1f'"$s"$'\x1f'"$branch"$'\x1f'"$model_eff")
      done
    done
  done

  # Nothing is spent until the first sample's own plan resolves: a brief with no
  # Acceptance:, or a flag the CLI rejects, would otherwise fail every sample
  # identically and leave a worktree behind for each one.
  local err rc outcome
  err="$(mktemp)"
  IFS=$'\x1f' read -r n w m s branch model_eff <<<"${plan[0]}"
  set +e
  bench_invoke "$repo" "$w" "$m" "$branch" --dry-run >/dev/null 2>"$err"
  rc=$?
  set -e
  if [[ "$rc" -ne 0 ]]; then
    printf 'error: the first sample cannot run; nothing was spent\n' >&2
    sed 's/^/       /' "$err" >&2
    rm -f "$err"
    return 3
  fi
  rm -f "$err"

  if [[ "$dry" -eq 1 ]]; then
    local -a plans=()
    err="$(mktemp)"
    for entry in "${plan[@]}"; do
      IFS=$'\x1f' read -r n w m s branch model_eff <<<"$entry"
      set +e
      outcome="$(bench_invoke "$repo" "$w" "$m" "$branch" --dry-run 2>"$err")"
      rc=$?
      set -e
      if [[ "$rc" -ne 0 ]]; then
        printf 'error: %s %s cannot run\n' "$w" "${model_eff:-default}" >&2
        sed 's/^/       /' "$err" >&2
        rm -f "$err"
        return 3
      fi
      plans+=("$outcome")
    done
    rm -f "$err"
    local doc
    doc="$(printf '%s\n' "${plans[@]}" | jq -s --arg id "$id" --argjson repeat "$repeat" \
      '{dry_run: true, id: $id, repeat: $repeat, samples: .}')"
    if [[ "$json" -eq 1 ]]; then
      printf '%s\n' "$doc"
    else
      printf '%s' "$doc" | jq -r '
        def pad($n): . as $s
          | if ($s | length) >= $n then $s[0:$n] else $s + (" " * ($n - ($s | length))) end;
        "benchmark \(.id)   (dry run: nothing is spent)",
        "  \(.samples | length) sample(s), repeat: \(.repeat)",
        "",
        "  " + ("worker" | pad(9)) + ("model" | pad(24)) + "branch",
        (.samples[] | "  " + (.worker | pad(9)) + (.model | pad(24)) + .branch)
      '
    fi
    return 0
  fi

  # The manifest first, then one row per sample as it finishes: a sweep that is
  # interrupted leaves a readable record of what ran and what never did.
  mkdir -p "$dir/runs"
  local runs_json
  runs_json="$(printf '%s\n' "${plan[@]}" | jq -Rn '[inputs | select(length > 0) | split("\u001f")
    | {index: (.[0] | tonumber), worker: .[1],
       model: (if .[2] == "" then null else .[2] end),
       effective_model: .[5], sample: (.[3] | tonumber), branch: .[4],
       status: "pending", exit_code: null, verdict: null, json: null}]')"
  jq -n --arg id "$id" --arg brief "$BENCH_BRIEF" --arg title "$title" \
    --arg category "$category" \
    --arg base "$(git -C "$repo" rev-parse HEAD)" \
    --arg started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson repeat "$repeat" \
    --argjson workers "$(printf '%s\n' "${workers[@]}" | jq -Rn '[inputs]')" \
    --argjson models "$(if [[ ${#models[@]} -gt 0 ]]; then printf '%s\n' "${models[@]}" | jq -Rn '[inputs]'; else printf 'null'; fi)" \
    --argjson runs "$runs_json" \
    '{id: $id, kind: "benchmark", brief: $brief, brief_title: $title,
      category: $category, base: $base,
      started_at: $started, finished_at: null, repeat: $repeat,
      workers: $workers, models: $models, runs: $runs}' >"$dir/manifest.json"

  local total=${#plan[@]} worst=0 verdict exitc
  for entry in "${plan[@]}"; do
    IFS=$'\x1f' read -r n w m s branch model_eff <<<"$entry"
    printf '[%s/%s] %-8s %-24s ' "$n" "$total" "$w" "$model_eff" >&2
    set +e
    bench_invoke "$repo" "$w" "$m" "$branch" >"$dir/runs/$n.out" 2>"$dir/runs/$n.stderr"
    rc=$?
    set -e
    if jq -e 'type == "object"' "$dir/runs/$n.out" >/dev/null 2>&1; then
      jq . "$dir/runs/$n.out" >"$dir/runs/$n.json" && rm -f "$dir/runs/$n.out"
    else
      jq -n --argjson code "$rc" '{verdict: "FAILED", exit_code: $code, reason: "no-json",
        acceptance: {result: "SKIPPED"}, tokens: null}' >"$dir/runs/$n.json"
    fi
    verdict="$(jq -r '.verdict // "FAILED"' "$dir/runs/$n.json" 2>/dev/null || printf 'FAILED')"
    exitc="$(jq -r '.exit_code // 0' "$dir/runs/$n.json" 2>/dev/null || printf '0')"
    [[ "$exitc" =~ ^[0-9]+$ ]] || exitc=0
    bench_update_run "$dir" "$n" "$(jq -nc --argjson ec "$exitc" --arg v "$verdict" \
      --arg j "runs/$n.json" '{status: "done", exit_code: $ec, verdict: $v, json: $j}')"
    printf '%s %ss\n' "$verdict" "$(jq -r '.duration_s // 0' "$dir/runs/$n.json" 2>/dev/null || printf '0')" >&2
    case "$exitc" in
    4) worst=4 ;;
    2 | 3)
      if [[ "$worst" -ne 4 ]]; then worst=2; fi
      ;;
    1)
      if [[ "$worst" -eq 0 ]]; then worst=1; fi
      ;;
    esac
  done

  jq --arg finished "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '.finished_at = $finished' \
    "$dir/manifest.json" >"$dir/manifest.json.tmp" &&
    mv "$dir/manifest.json.tmp" "$dir/manifest.json"

  local doc
  doc="$(bench_doc "$repo" "$dir")" || {
    printf 'error: could not aggregate %s\n' "$dir" >&2
    return 3
  }
  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
  else
    bench_render "$doc"
    printf '  files:   %s\n' "${dir#"$repo"/}"
  fi
  return "$worst"
}
