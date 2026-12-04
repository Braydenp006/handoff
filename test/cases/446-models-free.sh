# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: model presets and the free-plan marker ----------------------------
# The free flag is computed on the way out of `handoff models`, never in the
# cache, so a listing cached before the rule existed still comes back marked.
# The presets are the shipped list until the config names its own.

mod_home="$(mktemp -d)"
TMPDIRS+=("$mod_home")
mkdir -p "$mod_home/bin" "$mod_home/repo"
cat >"$mod_home/bin/opencode" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "mistral/zai-glm-5-3-flash" \
  "opencode/deepseek-v4.1-flash-free" "opencode/big-pickle"
EOF
chmod +x "$mod_home/bin/opencode"
git -C "$mod_home/repo" init -q
printf '{"workers":{"opencode":{"command":"opencode"}}}\n' >"$mod_home/repo/.handoff.json"
mf_env() {
  printf '%s\n' "XDG_CONFIG_HOME=$mod_home/config" "XDG_CACHE_HOME=$mod_home/cache" \
    "HANDOFF_MODELS_TIMEOUT=10" "PATH=$mod_home/bin:$FAKE_BIN:/usr/bin:/bin"
}

# The globs mark the -free id and big-pickle, and leave the rest alone; the
# shipped presets are eight, and nothing in the config says free_only yet.
if (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --json --worker opencode \
  >"$mod_home/out1.json" 2>&1) &&
  jq -e '
    .workers[0].source == "listed"
    and ([.workers[0].models[] | select(.id == "opencode/deepseek-v4.1-flash-free") | .free] == [true])
    and ([.workers[0].models[] | select(.id == "opencode/big-pickle") | .free] == [true])
    and ([.workers[0].models[] | select(.id == "mistral/zai-glm-5-3-flash") | .free] == [false])
    and .free_only == false and .pinned_from == "shipped"
    and (.presets | length) == 8
    and (.free_rule.opencode | length) == 2' \
    "$mod_home/out1.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "models marks the ids the free globs match, and ships eight presets"
  PASS=$((PASS + 1))
else
  printf 'FAIL models marks the ids the free globs match, and ships eight presets\n'
  head -3 "$mod_home/out1.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A cached listing gets the flag too: this call answers from the cache the
# first call wrote, which predates any free marking.
if (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --json --worker opencode) |
  jq -e '.workers[0].cached == true
    and ([.workers[0].models[] | select(.id == "opencode/big-pickle") | .free] == [true])' \
  >/dev/null 2>&1; then
  printf 'ok   %s\n' "a cached listing still gets the free flag"
  PASS=$((PASS + 1))
else
  printf 'FAIL a cached listing still gets the free flag\n'
  FAIL=$((FAIL + 1))
fi

# The flag is a machine setting: --user writes it, and the next listing reads it.
# The prose goes to a file rather than into `grep -q`, which would close the pipe
# on its match and make handoff's SIGPIPE fail the pipeline under `pipefail`.
if (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" config --user set models.free_only true \
  >/dev/null 2>&1) &&
  jq -e '.models.free_only == true' "$mod_home/config/handoff/config.json" >/dev/null 2>&1 &&
  (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --json --worker opencode) |
  jq -e '.free_only == true and (.presets | length) == 8' >/dev/null 2>&1 &&
  (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --worker opencode \
    >"$mod_home/prose.txt" 2>&1) &&
  grep -q 'free only: on' "$mod_home/prose.txt" &&
  grep -qF '(free)' "$mod_home/prose.txt"; then
  printf 'ok   %s\n' "config --user set models.free_only true turns the flag on"
  PASS=$((PASS + 1))
else
  printf 'FAIL config --user set models.free_only true turns the flag on\n'
  FAIL=$((FAIL + 1))
fi

# Anything but true/false is refused, with the same exit as every bad value.
set +e
(cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" config --user set models.free_only maybe \
  >"$mod_home/bad.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'models.free_only takes true or false' "$mod_home/bad.txt"; then
  printf 'ok   %s\n' "models.free_only refuses anything but true or false"
  PASS=$((PASS + 1))
else
  printf 'FAIL models.free_only refuses anything but true or false: exit %s\n' "$rc"
  sed 's/^/    /' "$mod_home/bad.txt"
  FAIL=$((FAIL + 1))
fi

# The config's own preset list wins: worker:model stays one entry, a bare
# worker keeps its configured model, and pinned_from says where it came from.
if (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" config --user set models.presets \
  "opencode:mistral/zai-glm-5-3-flash,vibe" >/dev/null 2>&1) &&
  (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --json --worker opencode) |
  jq -e '.pinned_from == "config" and (.presets | length) == 2
    and .presets[0] == {label: "opencode:mistral/zai-glm-5-3-flash",
                        worker: "opencode", model: "mistral/zai-glm-5-3-flash"}
    and .presets[1] == {label: "vibe", worker: "vibe", model: ""}' \
  >/dev/null 2>&1; then
  printf 'ok   %s\n' "models.presets in the config replaces the shipped list"
  PASS=$((PASS + 1))
else
  printf 'FAIL models.presets in the config replaces the shipped list\n'
  FAIL=$((FAIL + 1))
fi

# An entry that is neither a worker nor worker:model is refused, and the key is
# left alone.
set +e
(cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" config --user set models.presets \
  "opencode:a b" >"$mod_home/badp.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'not a preset: opencode:a b' "$mod_home/badp.txt"; then
  printf 'ok   %s\n' "models.presets refuses an entry that is not worker or worker:model"
  PASS=$((PASS + 1))
else
  printf 'FAIL models.presets refuses an entry that is not worker or worker:model: exit %s\n' "$rc"
  sed 's/^/    /' "$mod_home/badp.txt"
  FAIL=$((FAIL + 1))
fi

# An empty value deletes the key, so the shipped list comes back.
if (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" config --user set models.presets "" \
  >/dev/null 2>&1) &&
  jq -e '.models | has("presets") | not' \
    "$mod_home/config/handoff/config.json" >/dev/null 2>&1 &&
  (cd "$mod_home/repo" && env $(mf_env) "$HANDOFF" models --json --worker opencode) |
  jq -e '.pinned_from == "shipped" and (.presets | length) == 8' >/dev/null 2>&1; then
  printf 'ok   %s\n' "an empty models.presets restores the shipped list"
  PASS=$((PASS + 1))
else
  printf 'FAIL an empty models.presets restores the shipped list\n'
  FAIL=$((FAIL + 1))
fi
