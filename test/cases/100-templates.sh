# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Templates ---------------------------------------------------------------
# A template is documentation that runs: it must parse, and while unfinished it
# must refuse rather than write a plausible-but-wrong report.
bad=""
for f in "$ROOT"/share/workers/templates/*.sh; do
  bash -n "$f" 2>/dev/null || bad+=" $(basename "$f")"
done
if [[ -z "$bad" ]]; then
  printf 'ok   %s\n' "templates parse"
  PASS=$((PASS + 1))
else
  printf 'FAIL templates parse:%s\n' "$bad"
  FAIL=$((FAIL + 1))
fi

# The unfinished skeleton stops the run and says what to edit.
dir="$(new_repo)"
brief="$(write_brief "test -f hello.txt")"
mkdir -p "$dir/.handoff/workers"
cp "$ROOT/share/workers/templates/commandcode.sh" "$dir/.handoff/workers/commandcode.sh"
set_config "$dir" '.default_worker = "commandcode" | .workers.commandcode = {command: "opencode"}'
set +e
(cd "$dir" && HANDOFF_ALLOW_REPO_WORKERS=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" "$brief" >"$dir/out.txt" 2>&1)
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF "commandcode adapter is unfinished" "$dir/out.txt"; then
  printf 'ok   %s\n' "unfinished template refuses"
  PASS=$((PASS + 1))
else
  printf 'FAIL unfinished template refuses: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt"
  FAIL=$((FAIL + 1))
fi

# doctor flags the same thing instead of letting it look installed.
set +e
(cd "$dir" && HANDOFF_ALLOW_REPO_WORKERS=1 PATH="$FAKE_BIN:$PATH" "$HANDOFF" doctor >"$dir/doc.txt" 2>&1)
rc=$?
set -e
if grep -qF "still a template" "$dir/doc.txt" &&
  grep -qF "repo adapter" "$dir/doc.txt"; then
  printf 'ok   %s\n' "doctor warns on template"
  PASS=$((PASS + 1))
else
  printf 'FAIL doctor warns on template: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/doc.txt"
  FAIL=$((FAIL + 1))
fi

# A provider preset is a thin alias over the verified opencode adapter: the loop
# and the parsing are shared, only the provider and default model differ.
args="$(WORKER_DIR="$ROOT/share/workers" MODEL="" bash -c '
  source "$1/share/workers/templates/openrouter.sh"
  adapter_args "hi" ""
  printf "%s\n" "${ARGS[@]}"
' _ "$ROOT" 2>/dev/null)"
if grep -qxF "run" <<<"$args" && grep -qxF -- "--format" <<<"$args" &&
  grep -qxF "openrouter/anthropic/claude-sonnet-4.5" <<<"$args" &&
  [[ "$(WORKER_DIR="$ROOT/share/workers" bash -c '
      source "$1/share/workers/templates/openrouter.sh"; printf "%s" "$adapter_provider"' _ "$ROOT")" == "openrouter" ]]; then
  printf 'ok   %s\n' "provider preset delegates"
  PASS=$((PASS + 1))
else
  printf 'FAIL provider preset delegates\n'
  printf '%s\n' "$args" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# codex resumes with a subcommand, and that subcommand does not accept --json or
# --output-schema: the adapter must drop them or every resumed round fails.
fresh="$(bash -c 'source "$1/share/workers/codex.sh"; MODEL=x EFFORT=high SCHEMA=/s.json MAX_TURNS_SET=0 MAX_PRICE_SET=0; adapter_args "hi" ""; printf "%s\n" "${ARGS[@]}"' _ "$ROOT" 2>/dev/null)"
resumed="$(bash -c 'source "$1/share/workers/codex.sh"; MODEL=x EFFORT=high SCHEMA=/s.json MAX_TURNS_SET=0 MAX_PRICE_SET=0; adapter_args "hi" "ses_1"; printf "%s\n" "${ARGS[@]}"' _ "$ROOT" 2>/dev/null)"
if grep -qxF -- "--json" <<<"$fresh" && ! grep -qxF -- "--json" <<<"$resumed" &&
  grep -qxF "resume" <<<"$resumed" && grep -qxF "ses_1" <<<"$resumed"; then
  printf 'ok   %s\n' "codex resume drops --json"
  PASS=$((PASS + 1))
else
  printf 'FAIL codex resume drops --json\n'
  printf 'fresh:\n%s\nresumed:\n%s\n' "$fresh" "$resumed" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
