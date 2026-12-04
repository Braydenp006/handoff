# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# The TUI boots from `quota --cached` and then refreshes locally, so a live
# reading must survive both, and a cache torn by two racing writers must heal
# instead of refusing every later write.

qc_cache="$(mktemp -d)"
qc_home="$(mktemp -d)"
TMPDIRS+=("$qc_cache" "$qc_home")
mkdir -p "$qc_cache/handoff"
qc_file="$qc_cache/handoff/quota.json"
qc_repo="$(new_repo)"
# An hour-old live vibe reading, trusted for five minutes, then a torn tail.
qc_old=$(($(date +%s) - 3600))
cat >"$qc_file" <<JSON
{"version":1,"workers":{"vibe":{"source":"api.mistral.ai/v1/billing/budget","observed_at":"$(date -u -d "@$qc_old" +%Y-%m-%dT%H:%M:%SZ)","observed_epoch":$qc_old,"cache_ttl_s":300,"reason":null,"windows":[{"kind":"monthly","label":"vibe budget","window_s":null,"used_percentage":9,"resets_at":null,"limit":null,"used":null,"remaining":null,"unit":null,"note":null}]}}}
e}}}
JSON

qc() {
  (cd "$qc_repo" && XDG_CACHE_HOME="$qc_cache" HOME="$qc_home" MISTRAL_API_KEY="" \
    "$HANDOFF" quota --json --worker vibe "$@" 2>/dev/null)
}

qc_check() {
  local name="$1" ok="$2" out="$3"
  if [[ "$ok" == yes ]]; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$name"
    printf '%s\n' "$out" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
}

out="$(qc --cached)"
ok=no
jq -e '.workers[0].windows | length == 1' <<<"$out" >/dev/null 2>&1 && ok=yes
qc_check "--cached shows a reading past its ttl" "$ok" "$out"

out="$(qc --local)"
ok=no
jq -e '(.workers[0].windows | length == 1)
       and (.workers[0].reason | test("last live reading"))' <<<"$out" >/dev/null 2>&1 && ok=yes
qc_check "a local refresh keeps the last live reading" "$ok" "$out"

ok=no
jq -e '.workers.vibe.windows | length == 1' "$qc_file" >/dev/null 2>&1 && ok=yes
qc_check "a torn cache heals on the next write" "$ok" "$(cat "$qc_file")"
