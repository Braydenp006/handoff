# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the machine ledger keeps the three token kinds apart --------------------
# The ledger is read by column position, so the new columns go at the end and
# the rows written before them keep their eight fields.

new_header='timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance,input_tokens,output_tokens,cache_read_tokens'
old_header='timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance'

ldir="$(new_repo)"
lstate="$(mktemp -d)"
TMPDIRS+=("$lstate")
ledger="$lstate/handoff/spend.csv"

set +e
(cd "$ldir" && XDG_STATE_HOME="$lstate" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$(write_brief 'test -f hello.txt')" >"$ldir/ld1.txt" 2>&1)
rc_ld=$?
set -e
if [[ "$rc_ld" -eq 0 ]] && [[ "$(head -1 "$ledger" 2>/dev/null)" == "$new_header" ]] &&
  [[ "$(awk -F, 'END { print NF }' "$ledger" 2>/dev/null)" -eq 11 ]]; then
  printf 'ok   %s\n' "a run writes the eleven-column spend header"
  PASS=$((PASS + 1))
else
  printf 'FAIL a run writes the eleven-column spend header: exit %s\n' "$rc_ld"
  sed 's/^/    /' "$ldir/ld1.txt" "$ledger" 2>/dev/null
  FAIL=$((FAIL + 1))
fi

# A ledger written before the split is rewritten in place: the old row keeps its
# eight fields and the new row carries eleven.
ldir2="$(new_repo)"
lstate2="$(mktemp -d)"
TMPDIRS+=("$lstate2")
ledger2="$lstate2/handoff/spend.csv"
mkdir -p "$(dirname "$ledger2")"
printf '%s\n' "$old_header" >"$ledger2"
old_row="$(date -u +%Y-%m-01T00:00:01Z),$ldir2,vibe,mistral,default,3.5,1000,PASS"
printf '%s\n' "$old_row" >>"$ledger2"

set +e
(cd "$ldir2" && XDG_STATE_HOME="$lstate2" FAKE_MODE=ok PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" "$(write_brief 'test -f hello.txt')" >"$ldir2/ld2.txt" 2>&1)
rc_ld2=$?
set -e
if [[ "$rc_ld2" -eq 0 ]] && [[ "$(head -1 "$ledger2" 2>/dev/null)" == "$new_header" ]] &&
  [[ "$(sed -n '2p' "$ledger2" 2>/dev/null)" == "$old_row" ]] &&
  [[ "$(sed -n '3p' "$ledger2" 2>/dev/null | awk -F, '{ print NF }')" -eq 11 ]] &&
  [[ "$(wc -l <"$ledger2" 2>/dev/null)" -eq 3 ]]; then
  printf 'ok   %s\n' "an older ledger gains the new columns and keeps its rows"
  PASS=$((PASS + 1))
else
  printf 'FAIL an older ledger gains the new columns and keeps its rows: exit %s\n' "$rc_ld2"
  sed 's/^/    /' "$ldir2/ld2.txt" "$ledger2" 2>/dev/null
  FAIL=$((FAIL + 1))
fi
