# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: every fixture from hard up passes the gate --------------------
hard_ids=()
for meta in "$ROOT"/test/benchmarks/*/*/meta.json; do
  case "$(jq -r .difficulty "$meta")" in hard | harder | deadly | impossible | deadliest | opus-killer) ;; *) continue ;; esac
  hard_ids+=("$(basename "$(dirname "$(dirname "$meta")")")/$(basename "$(dirname "$meta")")")
done
hard_bad=""
for id in "${hard_ids[@]+"${hard_ids[@]}"}"; do
  out="$("$ROOT/test/hard-bench-gate.sh" "$id" 2>&1)" || hard_bad+="$out"$'\n'
done
if [[ -z "$hard_bad" ]]; then
  printf 'ok   %s\n' "every fixture from hard up passes the gate (${#hard_ids[@]} of them)"
  PASS=$((PASS + 1))
else
  printf 'FAIL hard fixtures\n%s' "$hard_bad" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
