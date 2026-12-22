# shellcheck shell=bash
# Google Colab compute units, for `handoff quota` and the TUI. A meter, not a worker: it never runs a brief.
# Reads Google's official Colab CLI (google-colab-cli), signed in on this machine.

adapter_provider=google

# The command to ask, or nothing when this machine has none (then no row is shown).
# HANDOFF_COLAB overrides it; ari-colab is a wrapper for machines without a keyring.
meter_command() {
  local c
  for c in "${HANDOFF_COLAB:-}" ari-colab colab; do
    [[ -n "$c" ]] && command -v "$c" && return 0
  done
  return 1
}

adapter_quota() {
  printf '%s' '{"reason": "Colab publishes its balance online only; --live asks it"}'
}

adapter_quota_probe() {
  local out balance rate active monthly cfg="${XDG_CONFIG_HOME:-$HOME/.config}/handoff/config.json"
  # No stdin: a signed-out CLI would otherwise wait for a login code.
  out="$("$(meter_command)" usage 2>&1 </dev/null)" || true
  balance="$(sed -n 's/^Current balance: \([0-9.]*\) compute units.*/\1/p' <<<"$out")"
  rate="$(sed -n 's/^Usage rate: \([0-9.]*\)\/hr.*/\1/p' <<<"$out")"
  active="$(sed -n 's/^Active assignments: \([0-9]*\).*/\1/p' <<<"$out")"
  [[ -n "$balance" ]] || {
    if grep -qiE 'authorize|Unauthorized' <<<"$out"; then
      echo "the Colab CLI is not signed in; run its usage command in a terminal" >&2
    else
      echo "the Colab CLI printed no balance" >&2
    fi
    return 1
  }
  # Google publishes the balance but not the plan's allowance, so a percentage needs quota.colab_units.
  monthly="$(jq -r '.quota.colab_units // empty' "$cfg" 2>/dev/null || true)"
  jq -nc --arg b "$balance" --arg r "${rate:-0}" --arg a "${active:-0}" --arg m "$monthly" '
    ($b | tonumber) as $b | ($r | tonumber) as $r | ($a | tonumber) as $a | ($m | tonumber? // null) as $m
    | {source: "colab usage", windows: [{
        kind: "balance", unit: "units", remaining: $b, limit: $m,
        used_percentage: (if ($m // 0) > 0 then (($m - $b) / $m * 100) else null end),
        label: ("\($b | round) units" + (if $a > 0 then ", \($a) on" else "" end)),
        note: ("\($b) units left, "
          + (if $a > 0 then "\($a) running at \($r) an hour" else "nothing running" end)
          + (if ($m // 0) > 0 then "" else "; for a bar: handoff config --user set quota.colab_units <per month>" end))}]}'
}
