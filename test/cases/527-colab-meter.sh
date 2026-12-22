# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# Colab's compute units are a row in `handoff quota`, and never a worker.
cm_bin="$(mktemp -d)"
cm_home="$(mktemp -d)"
TMPDIRS+=("$cm_bin" "$cm_home")
cm_repo="$(new_repo)"
cat >"$cm_bin/fake-colab" <<'SH'
#!/usr/bin/env bash
[[ "$1" == usage ]] || exit 2
[[ -n "${CM_SIGNED_OUT:-}" ]] && { echo "To authorize colab-cli, visit this URL"; exit 0; }
printf 'Current balance: 150.00 compute units\nUsage rate: 1.32/hr\nActive assignments: 1\n'
SH
chmod +x "$cm_bin/fake-colab"
cm_run() { # [VAR=value...] -- <handoff args>
  local vars=()
  while [[ "$1" != -- ]]; do vars+=("$1"); shift; done
  shift
  (cd "$cm_repo" && env XDG_CONFIG_HOME="$cm_home/config" XDG_CACHE_HOME="$cm_home/cache" \
    HANDOFF_COLAB="$cm_bin/fake-colab" "${vars[@]}" "$HANDOFF" "$@" 2>&1) || true
}
cm_check() { # <description> <output> <jq filter>
  if printf '%s' "$2" | jq -e "$3" >/dev/null 2>&1; then
    printf 'ok   %s\n' "$1"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$1"
    printf '%s\n' "$2" | head -5 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
}

cm_out="$(cm_run -- quota --json --live --refresh --worker colab)"
cm_check "colab without a monthly figure shows its balance and no percentage" "$cm_out" \
  '.workers[0] | .meter and .available and (.windows[0] | .used_percentage == null and .remaining == 150)'
cm_run -- config --user set quota.colab_units 200 >/dev/null
cm_out="$(cm_run -- quota --json --live --refresh --worker colab)"
cm_check "colab with a monthly figure shows how much of it is used" "$cm_out" \
  '.workers[0].windows[0] | .used_percentage == 25 and .label == "150 units, 1 on"'
cm_out="$(cm_run CM_SIGNED_OUT=1 -- quota --json --live --refresh --worker colab)"
cm_check "a signed-out colab says so and shows no number" "$cm_out" \
  '.workers[0] | (.available | not) and (.reason | test("not signed in"))'
cm_out="$(cm_run -- status --json)"
cm_check "colab is never listed as a worker" "$cm_out" '[.workers[]? | .name] | index("colab") == null'
