# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- config: the only writer of .handoff.json --------------------------------
# The TUI's Workers screen must not edit JSON itself, so every worker action is
# a core command. These are the ones it calls.
cfg_dir="$(new_repo)"
set +e
(cd "$cfg_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config add-worker vibe --model m1 >/dev/null 2>&1)
(cd "$cfg_dir" && "$HANDOFF" config set default_worker vibe >/dev/null 2>&1)
set -e
if jq -e '.workers.vibe.default == "m1" and .default_worker == "vibe"' "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config adds a worker and sets the default"
  PASS=$((PASS + 1))
else
  printf 'FAIL config adds a worker and sets the default\n'
  sed 's/^/    /' "$cfg_dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

# A worker may be configured with several models, and `default` says which one a
# run picks. `model` was the old name for that key: it is still read, and a write
# moves it, so an existing config keeps working without a migration step.
cfg_multi="$(new_repo)"
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.models \
  "alpha, beta/gamma:1, mistral-large" >/dev/null 2>&1)
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.default beta/gamma:1 >/dev/null 2>&1)
if jq -e '.workers.agy.models == ["alpha", "beta/gamma:1", "mistral-large"]
    and .workers.agy.default == "beta/gamma:1"' \
  "$cfg_multi/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "config writes the model list and default for a worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL config writes the model list and default for a worker\n'
  jq -c '.workers.agy' "$cfg_multi/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The old spelling keeps working: a config that says `model` still runs on it,
# and the first write of `default` moves the file to the one name.
cfg_legacy="$(new_repo)"
set_config "$cfg_legacy" '.workers.agy = {"model": "legacy-id"}'
legacy_model="$(cd "$cfg_legacy" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json |
  jq -r '.workers[] | select(.name == "agy") | .default_model')"
(cd "$cfg_legacy" && "$HANDOFF" config set workers.agy.default new-id >/dev/null 2>&1)
if [[ "$legacy_model" == "legacy-id" ]] &&
  jq -e '.workers.agy.default == "new-id" and (.workers.agy | has("model") | not)' \
    "$cfg_legacy/.handoff.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "a config that still says model keeps running, and migrates on write"
  PASS=$((PASS + 1))
else
  printf 'FAIL a config that still says model keeps running, and migrates on write\n'
  jq -c '.workers.agy' "$cfg_legacy/.handoff.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# An id is one token: a list that cannot be stored as ids is refused rather than
# written and puzzled over later.
set +e
(cd "$cfg_multi" && "$HANDOFF" config set workers.agy.models "ok, two words" \
  >"$cfg_multi/bad.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'not a model id' "$cfg_multi/bad.txt"; then
  printf 'ok   %s\n' "config refuses a model id that is not one token"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses a model id that is not one token: exit %s\n' "$rc"
  sed 's/^/    /' "$cfg_multi/bad.txt"
  FAIL=$((FAIL + 1))
fi

# Every configured model is priced, not only the one a run would pick: the table
# is what tells you which id still has no number.
(cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" config --user set \
  prices.alpha.in 1 >/dev/null 2>&1)
multi_prices="$(cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" prices --json 2>/dev/null)"
if jq -e '([.models[] | select(.model == "alpha")][0].priced == true)
    and ([.models[] | select(.model == "mistral-large")][0].priced == false)
    and ([.models[] | select(.model == "beta/gamma:1")][0].priced == false)' \
  <<<"$multi_prices" >/dev/null 2>&1; then
  printf 'ok   %s\n' "prices covers every model a worker is configured with"
  PASS=$((PASS + 1))
else
  printf 'FAIL prices covers every model a worker is configured with\n'
  jq -c '[.models[].model]' <<<"$multi_prices" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# status carries the default model and the set, so the interface can offer a
# switch without a second read of the config.
if (cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json) |
  jq -e '.workers[] | select(.name == "agy")
    | .default_model == "beta/gamma:1"
      and .models == ["alpha", "beta/gamma:1", "mistral-large"]' >/dev/null 2>&1; then
  printf 'ok   %s\n' "status carries the default model and the configured set"
  PASS=$((PASS + 1))
else
  printf 'FAIL status carries the default model and the configured set\n'
  (cd "$cfg_multi" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json) |
    jq -c '.workers[] | select(.name == "agy") | {default_model, models}' | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# doctor says what it cannot check: the old key name, and a default outside the
# configured list (a CLI may accept ids it will not list, so it warns).
cfg_doc="$(new_repo)"
set_config "$cfg_doc" '.workers.agy = {"model": "old-id", "models": ["a", "b"], "default": "c"}'
doc_out="$(cd "$cfg_doc" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor 2>&1)"
if grep -qF 'is the old name for the default model' <<<"$doc_out" &&
  grep -qF 'not in its .models list' <<<"$doc_out"; then
  printf 'ok   %s\n' "doctor names the old model key and a default outside the list"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor names the old model key and a default outside the list\n'
  sed 's/^/    /' <<<"$doc_out" | grep -E 'model|✗' | head -5
  FAIL=$((FAIL + 1))
fi

set_config "$cfg_doc" '.workers.agy.models = "not-a-list"'
set +e
(cd "$cfg_doc" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$cfg_doc/badlist.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 1 ]] && grep -qF 'must be a list of model ids' "$cfg_doc/badlist.txt"; then
  printf 'ok   %s\n' "doctor fails a model set that is not a list"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor fails a model set that is not a list: exit %s\n' "$rc"
  grep -E 'model' "$cfg_doc/badlist.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A write must not change the file's permissions: the temp file is copied over
# it, not moved onto it.
chmod 640 "$cfg_dir/.handoff.json"
(cd "$cfg_dir" && "$HANDOFF" config disable vibe >/dev/null 2>&1)
mode="$(stat -c '%a' "$cfg_dir/.handoff.json")"
enabled="$(cd "$cfg_dir" && "$HANDOFF" status --json | jq -r '.workers[] | select(.name=="vibe") | .enabled')"
if [[ "$mode" == "640" ]] && [[ "$enabled" == "false" ]] &&
  jq -e . "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config disable keeps the mode and stays valid json"
  PASS=$((PASS + 1))
else
  printf 'FAIL config disable keeps the mode and stays valid json: mode=%s enabled=%s\n' "$mode" "$enabled"
  FAIL=$((FAIL + 1))
fi

# A disabled worker is refused, so the toggle is real rather than decoration.
brief="$(write_brief 'test -f hello.txt')"
set +e
(cd "$cfg_dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$cfg_dir/nope.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "disabled" "$cfg_dir/nope.txt"; then
  printf 'ok   %s\n' "a disabled worker is refused"
  PASS=$((PASS + 1))
else
  printf 'FAIL a disabled worker is refused: exit %s\n' "$rc"
  sed 's/^/    /' "$cfg_dir/nope.txt"
  FAIL=$((FAIL + 1))
fi

(cd "$cfg_dir" && "$HANDOFF" config enable vibe >/dev/null 2>&1)
set +e
(cd "$cfg_dir" && "$HANDOFF" config set no.such.key 1 >"$cfg_dir/k.txt" 2>&1)
rc=$?
set -e
unknown_rc=$rc
set +e
(cd "$cfg_dir" && "$HANDOFF" config add-worker nosuchworker >"$cfg_dir/n.txt" 2>&1)
rc2=$?
set -e
set +e
(cd "$cfg_dir" && "$HANDOFF" config set timeouts.worker soon >"$cfg_dir/t.txt" 2>&1)
rc3=$?
set -e
if [[ "$unknown_rc" -eq 3 && "$rc2" -eq 3 && "$rc3" -eq 3 ]] &&
  grep -qF "unknown key" "$cfg_dir/k.txt" &&
  grep -qF "no adapter for nosuchworker" "$cfg_dir/n.txt" &&
  grep -qF "needs a number" "$cfg_dir/t.txt"; then
  printf 'ok   %s\n' "config refuses an unknown key, worker and non-number"
  PASS=$((PASS + 1))
else
  printf 'FAIL config refuses an unknown key, worker and non-number: %s %s %s\n' "$unknown_rc" "$rc2" "$rc3"
  FAIL=$((FAIL + 1))
fi

(cd "$cfg_dir" && "$HANDOFF" config remove-worker vibe >/dev/null 2>&1)
if jq -e '.workers | has("vibe") | not' "$cfg_dir/.handoff.json" >/dev/null; then
  printf 'ok   %s\n' "config removes a worker from the config"
  PASS=$((PASS + 1))
else
  printf 'FAIL config removes a worker from the config\n'
  sed 's/^/    /' "$cfg_dir/.handoff.json"
  FAIL=$((FAIL + 1))
fi

set +e
bare="$(mktemp -d)"
TMPDIRS+=("$bare")
git -C "$bare" init -q
(cd "$bare" && "$HANDOFF" config >"$bare/c.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "run handoff init first" "$bare/c.txt"; then
  printf 'ok   %s\n' "config without a file points at init"
  PASS=$((PASS + 1))
else
  printf 'FAIL config without a file points at init: exit %s\n' "$rc"
  sed 's/^/    /' "$bare/c.txt"
  FAIL=$((FAIL + 1))
fi

# Run on its own, this file needs the one-run repo 120-status-tui.sh leaves in $dir.
if [[ -z "${dir:-}" ]]; then
  dir="$(new_repo)"
  (cd "$dir" && FAKE_MODE=ok FAKE_COST=0.25 FAKE_MODEL_USED=glm-5-3 PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" --worker vibe --model glm-5 "$(write_brief "test -f hello.txt")" >/dev/null 2>&1) || true
fi

# Every view renders without a terminal, which is how a TUI stays testable.
bad=""
for view in overview workers history run models planned; do
  out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump "$view" 2>&1)" || bad+=" $view"
  [[ -n "$out" ]] || bad+=" $view(empty)"
done
if [[ -z "$bad" ]]; then
  printf 'ok   %s\n' "tui dump every view"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui dump every view:%s\n' "$bad"
  FAIL=$((FAIL + 1))
fi

# The overview is the landing screen: system, workers and usage in one place,
# because those are the three things a first look is for.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump overview 2>&1)"
if grep -qF "SYSTEM" <<<"$out" && grep -qF "WORKERS" <<<"$out" &&
  grep -qF "USAGE" <<<"$out" && grep -qF "config" <<<"$out" &&
  grep -qF "doctor" <<<"$out" && grep -qF "agy" <<<"$out"; then
  printf 'ok   %s\n' "tui overview holds system, workers and usage"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui overview holds system, workers and usage\n'
  printf '%s\n' "$out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A narrow terminal clips to its own width instead of overflowing, and a wide one
# spends the space: the layout is measured, not assumed.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump workers --width 40 2>&1)"
wide="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" tui --dump workers --width 120 2>&1)"
widest="$(printf '%s\n' "$wide" | awk '{ if (length > n) n = length } END { print n + 0 }')"
if [[ -n "$out" ]] && awk 'length > 40 {bad=1} END {exit bad}' <<<"$out" &&
  grep -q "…" <<<"$out" && [[ "$widest" -gt 90 ]]; then
  printf 'ok   %s\n' "tui layout follows the terminal width"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui layout follows the terminal width (widest wide line: %s)\n' "$widest"
  printf '%s\n' "$out" | awk 'length > 40 {print "    long: " $0}'
  FAIL=$((FAIL + 1))
fi

# A console that cannot draw the box gets the plain version, and LANG=C must
# never turn a frame into a traceback.
out="$(cd "$dir" && PATH="$FAKE_BIN:$PATH" HANDOFF_ASCII=1 LC_ALL=C LANG=C \
  "$HANDOFF" tui --dump overview 2>&1)"
if grep -q -- "---" <<<"$out" && ! grep -q "─" <<<"$out"; then
  printf 'ok   %s\n' "tui falls back to ascii on request"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui falls back to ascii on request\n'
  printf '%s\n' "$out" | head -5 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# Piped output is not a terminal: refuse instead of drawing escape codes.
set +e
(cd "$dir" && "$HANDOFF" tui >"$dir/tui.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 2 ]] && grep -qF "needs a terminal" "$dir/tui.txt"; then
  printf 'ok   %s\n' "tui refuses without a terminal"
  PASS=$((PASS + 1))
else
  printf 'FAIL tui refuses without a terminal: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/tui.txt"
  FAIL=$((FAIL + 1))
fi

# Outside a repo, config edits the machine defaults, and init seeds a new repo
# from them; a later edit inside the repo stays in that repo.
seed_home="$(mktemp -d)"
TMPDIRS+=("$seed_home")
seed_repo="$(new_repo)"
rm -f "$seed_repo/.handoff.json"
set +e
(cd "$seed_home" && XDG_CONFIG_HOME="$seed_home/cfg" "$HANDOFF" config set timeouts.worker 99 >/dev/null 2>&1)
(cd "$seed_home" && XDG_CONFIG_HOME="$seed_home/cfg" "$HANDOFF" config set workers.vibe.max_turns 7 >/dev/null 2>&1)
(cd "$seed_repo" && XDG_CONFIG_HOME="$seed_home/cfg" "$HANDOFF" init --yes >/dev/null 2>&1)
(cd "$seed_repo" && XDG_CONFIG_HOME="$seed_home/cfg" "$HANDOFF" config set timeouts.worker 5 >/dev/null 2>&1)
set -e
if jq -e '.timeouts == {worker: 5, accept: 600} and .workers.vibe.max_turns == 7
    and .forbidden == [".handoff.json"]' "$seed_repo/.handoff.json" >/dev/null 2>&1 &&
  jq -e '.timeouts.worker == 99' "$seed_home/cfg/handoff/config.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "init seeds a new repo from the machine defaults set outside any repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL init seeds a new repo from the machine defaults set outside any repo\n'
  cat "$seed_repo/.handoff.json" "$seed_home/cfg/handoff/config.json" 2>&1 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
