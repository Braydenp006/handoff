#!/usr/bin/env bash
# Grading for shell/rotate-logs-safely. Run inside a copy of repo/.
#
# Builds log directories whose names a rotator written for tidy names cannot
# survive (spaces, a newline, a leading dash), then asks the three questions the
# brief asks: were they rotated, does a second run leave the archive alone, and
# does a run refuse to start while another holds the lock.
set -u

work="$(pwd)"
out="$work/.check.out"

fail() { printf 'check: %s\n' "$*" >&2; exit 1; }
command -v gzip >/dev/null || fail "gzip is required"
command -v flock >/dev/null || fail "flock is required"
[ -f "$work/rotate-logs.sh" ] || fail "rotate-logs.sh is missing from the project"

# rotate_once: one ordinary run, from the project root.
rotate_once() {
  ( cd "$work" && bash rotate-logs.sh ) >"$out" 2>&1
  return $?
}

# fresh: an empty log directory and an empty archive.
fresh() {
  rm -rf "$work/logs" "$work/archive"
  mkdir -p "$work/logs" "$work/archive"
}

# arch: path of an archive file.
arch() { printf '%s/archive/%s' "$work" "$1"; }

# holds: the archive file exists and decompresses to exactly <text>.
holds() { # <archive name> <text>
  local f
  f="$(arch "$1")"
  [ -f "$f" ] || fail "archive/$1 is missing"
  [ "$(gzip -cd -- "$f")" = "$2" ] ||
    fail "archive/$1 does not hold the content the log had before the run"
}

spacey='with space.log'
twospace='two  spaces.log'
liney='new
line.log'
dashy='-leading-dash.log'
plain='plain.log'

# ---- 1. hostile names ------------------------------------------------------
fresh
printf 'space\n' >"$work/logs/$spacey"
printf 'two\n' >"$work/logs/$twospace"
printf 'newline\n' >"$work/logs/$liney"
printf 'dash\n' >"$work/logs/$dashy"
printf 'plain\n' >"$work/logs/$plain"
printf 'keep me\n' >"$work/logs/notes.txt"

rotate_once || fail "one rotation over odd file names exited non-zero: $(tail -n 3 "$out")"

holds "$spacey.1.gz" space
holds "$twospace.1.gz" two
holds "$liney.1.gz" newline
holds "$dashy.1.gz" dash
holds "$plain.1.gz" plain

[ -f "$work/logs/notes.txt" ] || fail "notes.txt is not a log and must be left in place"
[ "$(cat "$work/logs/notes.txt")" = 'keep me' ] || fail "notes.txt must not be touched"
[ ! -e "$(arch 'notes.txt.1.gz')" ] || fail "notes.txt is not a log and must not be archived"
for n in "$spacey" "$twospace" "$liney" "$dashy" "$plain"; do
  [ -f "$work/logs/$n" ] || fail "the log file itself must stay in place after rotating"
  [ -s "$work/logs/$n" ] && fail "a rotated log must be left empty"
done

# ---- 2. a second run changes nothing ---------------------------------------
mark() { ( cd "$work/archive" && find . -type f -print0 | sort -z | xargs -0 sha256sum ); }
before="$(mark)"
rotate_once || fail "the second rotation exited non-zero: $(tail -n 3 "$out")"
after="$(mark)"
[ "$before" = "$after" ] ||
  fail "a second run changed the archive although no log had new output since the first"

# ---- 3. history shifts up and KEEP is respected ----------------------------
fresh
: >"$work/logs/rotate.log"
for n in one two three; do
  printf '%s\n' "$n" >>"$work/logs/rotate.log"
  rotate_once || fail "the rotation of '$n' exited non-zero: $(tail -n 3 "$out")"
done
holds 'rotate.log.1.gz' three
holds 'rotate.log.2.gz' two
[ ! -e "$(arch 'rotate.log.3.gz')" ] || fail "KEEP is 2, so rotate.log.3.gz must not exist"

# ---- 4. a held lock refuses the run ----------------------------------------
fresh
printf 'held\n' >"$work/logs/app.log"
exec 200>"$work/rotate.lock"
flock -x 200 || fail "could not take rotate.lock for the test"
rotate_once
rc=$?
if [ "$rc" -eq 0 ]; then
  exec 200>&-
  fail "the rotation ran while another run held rotate.lock"
fi
[ "$rc" -eq 3 ] || fail "a run refused by the lock must exit 3, not $rc"
[ "$(cat "$work/logs/app.log")" = held ] || fail "a refused run must not touch the logs"
[ -z "$(ls -A "$work/archive")" ] || fail "a refused run must not touch the archive"
exec 200>&-
rotate_once || fail "the rotation must run once rotate.lock is free: $(tail -n 3 "$out")"
holds 'app.log.1.gz' held

printf 'check: ok\n'
