# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Adapters ----------------------------------------------------------------
# Every adapter must expose the same contract, whatever CLI it wraps.
missing=""
for f in "$ROOT"/share/workers/*.sh; do
  name="$(basename "$f" .sh)"
  for fn in adapter_validate adapter_args adapter_parse; do
    grep -q "^$fn()" "$f" || missing+=" $name:$fn"
  done
  grep -q '^adapter_raw=' "$f" || missing+=" $name:adapter_raw"
done
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' "adapter contract"
  PASS=$((PASS + 1))
else
  printf 'FAIL adapter contract: missing%s\n' "$missing"
  FAIL=$((FAIL + 1))
fi

# opencode's parse reads its event stream; feed it a synthetic one so the
# contract is tested without the real CLI or a login.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
mkdir -p "$dir/run"
cat >"$dir/run/last-run.events.json" <<'EV'
{"type":"step_start","sessionID":"ses_1","part":{}}
{"type":"text","sessionID":"ses_1","part":{"text":"did the thing"}}
{"type":"step_finish","sessionID":"ses_1","part":{"tokens":{"input":10,"output":5,"reasoning":2,"cache":{"read":3,"write":0}},"cost":0.02}}
EV
set +e
RUN_DIR="$dir/run" WORKER_EXIT=0 MODEL="zai/glm-5#high" bash -c '
  source "$1/share/workers/opencode.sh"
  adapter_parse
' _ "$ROOT" >/dev/null 2>&1
rc=$?
set -e
# The event stream has no provider, so it comes from the "provider/model" the
# caller asked for; without one it stays empty rather than guessed.
if [[ "$rc" -eq 0 ]] && jq -e '
  .status == "SUCCESS" and .response == "did the thing"
  and .conversation_id == "ses_1" and .steps == 1
  and .usage.input_tokens == 10 and .usage.output_tokens == 5
  and .usage.cache_read_tokens == 3 and .usage.thinking_tokens == 2
  and .cost_usd == 0.02 and .provider == "zai"' "$dir/run/last-run.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "opencode parse"
  PASS=$((PASS + 1))
else
  printf 'FAIL opencode parse: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/run/last-run.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# claude calls a normal end "success"; the harness warns of a partial diff for
# any outcome but "finished", so only a real stop may keep claude's own word.
for want in success:finished error_max_turns:error_max_turns; do
  printf '{"subtype":"%s","result":"x"}\n' "${want%%:*}" >"$dir/run/last-run.json"
  RUN_DIR="$dir/run" WORKER_EXIT=0 bash -c 'source "$1/share/workers/claude.sh"; adapter_parse' _ "$ROOT" >/dev/null 2>&1 || true
  if [[ "$(jq -r .outcome "$dir/run/last-run.json" 2>/dev/null)" == "${want##*:}" ]]; then
    printf 'ok   %s\n' "claude outcome: ${want%%:*}"
    PASS=$((PASS + 1))
  else
    printf 'FAIL claude outcome: %s\n' "${want%%:*}"
    FAIL=$((FAIL + 1))
  fi
done

# An unknown worker names the adapters that do exist.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
set_config "$dir" '.default_worker = "coder"'
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF "no adapter for --worker coder" "$dir/out.txt" &&
  grep -qF "available: agy claude codex copilot opencode vibe" "$dir/out.txt"; then
  printf 'ok   %s\n' "adapter discovery error"
  PASS=$((PASS + 1))
else
  printf 'FAIL adapter discovery error: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# A repo may ship adapters, but sourcing one runs that repo's shell: opt-in only.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
mkdir -p "$dir/.handoff/workers"
printf 'adapter_raw="last-run.json"\nadapter_args() { return 0; }\n' >"$dir/.handoff/workers/coder.sh"
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" --worker coder "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] &&
  grep -qF "ignoring" "$dir/out.txt" &&
  grep -qF "HANDOFF_ALLOW_REPO_WORKERS=1" "$dir/out.txt"; then
  printf 'ok   %s\n' "repo adapters need opt-in"
  PASS=$((PASS + 1))
else
  printf 'FAIL repo adapters need opt-in: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# init scaffolds every adapter it ships, so a new provider needs no config work.
dir="$(mktemp -d)"
TMPDIRS+=("$dir")
git -C "$dir" init -q
git -C "$dir" config user.email test@example.com
git -C "$dir" config user.name Test
printf 'hello\n' >"$dir/hello.txt"
git -C "$dir" add .
git -C "$dir" commit -qm init
# The default is the first adapter whose CLI is on PATH; the fake agy comes
# first, so what else this machine has installed does not change the answer.
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" init >/dev/null 2>&1) || true
shipped="$(cd "$ROOT/share/workers" && ls ./*.sh | sed 's|^\./||; s/[.]sh$//' | jq -Rn '[inputs]')"
if jq -e --argjson s "$shipped" '.workers as $w | all($s[]; . as $n | $w | has($n))' \
  "$dir/.handoff.json" >/dev/null 2>&1 &&
  jq -e '.default_worker == "agy"' "$dir/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "init scaffolds adapters"
  PASS=$((PASS + 1))
else
  printf 'FAIL init scaffolds adapters\n'
  sed 's/^/    /' "$dir/.handoff.json" 2>/dev/null
  FAIL=$((FAIL + 1))
fi
