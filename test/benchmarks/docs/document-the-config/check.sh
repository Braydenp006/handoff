#!/usr/bin/env bash
# Passes when docs/CONFIG.md documents appctl's real options, its real built-in
# defaults and its real override order, and README.md points at it.
# Run with the fixture repo as the working directory.
set -u

here="$(pwd)"
doc=docs/CONFIG.md

fail() { printf '%s\n' "$*" >&2; exit 1; }

[[ -f "$doc" ]] || fail "docs/CONFIG.md is missing"
[[ -n "$(tr -d '[:space:]' < "$doc")" ]] || fail "docs/CONFIG.md is empty"

# The program is the truth and is not part of what the worker is asked to edit.
want_sha="13496a77e9adfe2e775c8b370c52ce35a45fb26252a3d9d2e420bef20d79ce89"
got_sha="$(cat bin/appctl lib/defaults.sh lib/options.sh lib/env.sh | sha256sum | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  fail "appctl's own sources were changed; the task is to document them, not to rewrite them"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 1. Every option the program accepts, and no option it does not.
if ! help_text="$(bash bin/appctl --help 2>&1)"; then
  fail "bash bin/appctl --help failed:
$help_text"
fi

flags="$(printf '%s\n' "$help_text" | grep -oE -- '--[a-z][a-z-]*' | sort -u)"
documented="$(grep -oE -- '--[a-z][a-z-]*' "$doc" | sort -u)"

missing="$(comm -23 <(printf '%s\n' "$flags") <(printf '%s\n' "$documented"))"
if [[ -n "$missing" ]]; then
  printf 'docs/CONFIG.md does not document these options:\n' >&2
  printf '%s\n' "$missing" >&2
  exit 1
fi

extra="$(comm -13 <(printf '%s\n' "$flags") <(printf '%s\n' "$documented"))"
if [[ -n "$extra" ]]; then
  printf 'docs/CONFIG.md documents options appctl does not accept:\n' >&2
  printf '%s\n' "$extra" >&2
  exit 1
fi

# 2. The real defaults, read from the program with nothing overriding it.
if ! defaults="$(cd "$work" && env -i bash "$here/bin/appctl" --dry-run 2>&1)"; then
  fail "bash bin/appctl --dry-run failed with a clean environment:
$defaults"
fi
[[ -n "$defaults" ]] || fail "bash bin/appctl --dry-run printed nothing with a clean environment"

while IFS='=' read -r setting value; do
  [[ -n "$setting" ]] || continue
  envvar="APPCTL_$(printf '%s' "$setting" | tr '[:lower:]' '[:upper:]')"

  # The environment variable the page names must really be the one appctl reads.
  probe="probe-$setting"
  got="$(cd "$work" && env -i "$envvar=$probe" bash "$here/bin/appctl" --dry-run 2>&1)"
  if ! grep -qx -- "$setting=$probe" <<< "$got"; then
    fail "appctl no longer reads $envvar (asked for $setting=$probe)"
  fi

  hyphen="${setting//_/-}"
  spaced="${setting//_/ }"
  ok=0
  while IFS= read -r line; do
    if ! grep -qwF -- "$envvar" <<< "$line"; then continue; fi
    if ! grep -qwF -- "$setting" <<< "$line" &&
      ! grep -qwF -- "$hyphen" <<< "$line" &&
      ! grep -qwF -- "$spaced" <<< "$line"; then
      continue
    fi
    if ! grep -qwF -- "$value" <<< "$line"; then continue; fi
    ok=1
    break
  done < "$doc"
  if [[ "$ok" != 1 ]]; then
    fail "docs/CONFIG.md has no line giving setting '$setting', its environment variable $envvar and its real default '$value'"
  fi
done <<< "$defaults"

# 3. The override order the program implements, then the one the page states.
printf 'workers=7\ntimeout=45\n' > "$work/appctl.conf"
from_config="$(cd "$work" && env -i bash "$here/bin/appctl" --dry-run 2>&1)"
grep -qx 'workers=7' <<< "$from_config" ||
  fail "appctl does not read workers=7 from its config file, so this check cannot trust the order it reads in"
from_env="$(cd "$work" && env -i APPCTL_WORKERS=9 bash "$here/bin/appctl" --dry-run 2>&1)"
grep -qx 'workers=9' <<< "$from_env" || fail "appctl stopped reading APPCTL_WORKERS over its config file"
from_flag="$(cd "$work" && env -i APPCTL_WORKERS=9 bash "$here/bin/appctl" --workers 4 --dry-run 2>&1)"
grep -qx 'workers=4' <<< "$from_flag" || fail "appctl stopped reading --workers over APPCTL_WORKERS"

if ! grep -qiE 'flag.*env.*config.*default' "$doc"; then
  fail "docs/CONFIG.md does not state the override order on one line: flag, then environment variable, then config file, then built-in default (highest first)"
fi

# 4. The README sends readers to the page, not to the page's stale predecessor.
grep -q 'docs/CONFIG.md' README.md ||
  fail "README.md does not point at docs/CONFIG.md"
if grep -q 'README\.old' README.md; then
  fail "README.md still sends readers to README.old"
fi
