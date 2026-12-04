# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# workers.<name>.slim trims what codex and copilot re-send on every step, and
# codex gets a strict copy of the report schema (OpenAI rejects an open one).
ws_dir="$(mktemp -d)"
TMPDIRS+=("$ws_dir")
printf '%s\n' '{"workers":{"codex":{"slim":true},"copilot":{"slim":true}}}' >"$ws_dir/on.json"
printf '%s\n' '{}' >"$ws_dir/off.json"

ws_args() { # <worker> <config>
  RUN_DIR="$ws_dir" CONFIG_READ="$2" SHARE_DIR="$ROOT/share" SCHEMA="$ROOT/share/report.schema.json" \
    WORKER_CMD="$1" MODEL="" EFFORT="" bash -c '
    source "$SHARE_DIR/workers/$0.sh"; adapter_args "do it" ""; printf "%s\n" "${ARGS[@]}"' "$1"
}

ws_check() { # <name> <ok>
  if [[ "$2" == yes ]]; then
    printf 'ok   %s\n' "$1"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$1"
    FAIL=$((FAIL + 1))
  fi
}

on="$(ws_args codex "$ws_dir/on.json")"
off="$(ws_args codex "$ws_dir/off.json")"
ok=no
grep -qx 'browser_use' <<<"$on" && grep -qF 'model_instructions_file=' <<<"$on" &&
  grep -qF 'web_search="disabled"' <<<"$on" && ! grep -qF -- '--disable' <<<"$off" && ok=yes
ws_check "codex slim disables tools and swaps the instructions" "$ok"

ok=no
jq -e '.additionalProperties == false and (.required | index("notes"))
  and .properties.findings.items.additionalProperties == false' \
  "$ws_dir/codex.schema.json" >/dev/null 2>&1 && ok=yes
ws_check "codex gets a strict report schema" "$ok"

on="$(ws_args copilot "$ws_dir/on.json")"
off="$(ws_args copilot "$ws_dir/off.json")"
ok=no
grep -qx -- '--excluded-tools' <<<"$on" && grep -qx 'web_fetch' <<<"$on" &&
  grep -qx -- '--disable-builtin-mcps' <<<"$on" && ! grep -qF -- '--excluded-tools' <<<"$off" && ok=yes
ws_check "copilot slim hides the tools a brief never needs" "$ok"
