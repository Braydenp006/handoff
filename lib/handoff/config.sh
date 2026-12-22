#!/usr/bin/env bash
# config.sh — the two config files, and the only writer of .handoff.json
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# --- the machine layer --------------------------------------------------------
# Two config files, two kinds of fact.
#
#   $repo/.handoff.json            what is true of THIS repo: forbidden paths,
#                                 refuse_if_exists, branch_prefix, worker card.
#   $XDG_CONFIG_HOME/handoff/config.json
#                                 what is true of THIS MACHINE: which CLIs are
#                                 installed, which model each should use, the
#                                 default worker, timeouts, warnings, preflight
#                                 limits, quota and credits.
#
# The machine file is the base and the repo file overrides it, key by key. Only
# the keys below may travel that way: a stray "forbidden" in a user file must
# never silently protect every repository on the machine.
USER_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/handoff/config.json"
USER_KEYS='["default_worker","workers","routing","timeouts","continue","warnings","preflight","quota","credits","models"]'

# The repo file with the machine file underneath it. Prints the repo file alone
# when there is no user file, and never fails a run because one is malformed:
# doctor reports that instead.
effective_config() { # <repo config path>
  local repo_cfg="${1:-}"
  # A repo file the user chose not to use: their own settings, plus the repo's
  # forbidden paths and refuse_if_exists, which can only make a run stricter.
  if [[ "${HANDOFF_REPO_CONFIG:-}" == ignore && -f "$repo_cfg" ]]; then
    jq -s --argjson keys "$USER_KEYS" '
      (.[0] // {} | with_entries(select(.key as $k | $keys | index($k))))
      + ((.[1] // {}) | with_entries(select(.key == "forbidden" or .key == "refuse_if_exists")))' \
      <(if [[ -f "$USER_CONFIG" ]]; then cat "$USER_CONFIG"; else printf '{}'; fi) "$repo_cfg" 2>/dev/null && return 0
    printf '{}\n'
    return 0
  fi
  if [[ -f "$repo_cfg" && -f "$USER_CONFIG" ]]; then
    jq -s --argjson keys "$USER_KEYS" '
      (.[0] // {} | with_entries(select(.key as $k | $keys | index($k)))) as $user
      | (.[1] // {}) as $repo
      | $user * $repo' "$USER_CONFIG" "$repo_cfg" 2>/dev/null && return 0
  fi
  if [[ -f "$repo_cfg" ]]; then
    cat "$repo_cfg"
  else
    printf '{}\n'
  fi
}

# One merged file per process, so every existing reader keeps passing a path to
# jq and none of them has to know there are two configs. Removed by on_exit.
CFG_MERGED=""
cfg_merged() { # <repo config path> -> path to the merged view
  if [[ -z "$CFG_MERGED" ]]; then
    CFG_MERGED="$(mktemp "${TMPDIR:-/tmp}/handoff-config.XXXXXX" 2>/dev/null)" || {
      CFG_MERGED=""
      printf '%s' "$1"
      return 0
    }
    if ! effective_config "$1" >"$CFG_MERGED" 2>/dev/null; then
      cp "$1" "$CFG_MERGED" 2>/dev/null || printf '{}\n' >"$CFG_MERGED"
    fi
  fi
  printf '%s' "$CFG_MERGED"
}

cfg() { jq -r "$1 // empty" "$CONFIG_READ"; }

# --- whose config is this -----------------------------------------------------
# A repo's .handoff.json chooses the command each worker runs as and the file
# sent to the model as the worker card, so a config from someone else's repo is
# not used until the user says so. Yours (origin owned by you, or no origin at
# all) is used as before, on any machine. Who "you" are: trust.owners in the
# user config, else `git config github.user`, else the login `gh` is signed in
# as. A yes to someone else's file is remembered by its hash, so an edit to it
# (a pull, say) asks again.
TRUST_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/trusted-configs"

repo_origin_owner() { # <repo> -> host/owner of origin, or nothing
  local url host rest
  url="$(git -C "$1" remote get-url origin 2>/dev/null)" || return 0
  url="${url%/}"
  case "$url" in
  *://*)
    url="${url#*://}"
    url="${url#*@}"
    host="${url%%/*}"
    rest="${url#*/}"
    ;;
  *@*:*)
    url="${url#*@}"
    host="${url%%:*}"
    rest="${url#*:}"
    ;;
  *) return 0 ;; # a path on this disk
  esac
  [[ "$rest" == */* ]] || return 0
  printf '%s/%s\n' "${host%%:*}" "${rest%%/*}" | tr '[:upper:]' '[:lower:]'
}

my_owner_names() { # one name per line, lower case: host/owner or a bare owner
  local login
  if [[ -f "$USER_CONFIG" ]] &&
    jq -e '.trust.owners | type == "array" and length > 0' "$USER_CONFIG" >/dev/null 2>&1; then
    jq -r '.trust.owners[] | strings' "$USER_CONFIG" | tr '[:upper:]' '[:lower:]'
    return 0
  fi
  login="$(git config --get github.user 2>/dev/null || true)"
  if [[ -z "$login" ]] && command -v gh >/dev/null 2>&1; then
    login="$(timeout 5 gh api user --jq .login 2>/dev/null || true)"
    [[ -n "$login" ]] && login="github.com/$login"
  fi
  [[ -n "$login" ]] && printf '%s\n' "$login" | tr '[:upper:]' '[:lower:]'
  return 0
}

owner_is_mine() { # <host/owner>
  local name
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if [[ "$name" == */* ]]; then
      [[ "$name" == "$1" ]] && return 0
    else
      [[ "$name" == "${1#*/}" ]] && return 0
    fi
  done < <(my_owner_names)
  return 1
}

config_hash() { sha256sum "$1" | awk '{print $1}'; }

trust_config_file() { # <config path> <label>
  mkdir -p "$(dirname "$TRUST_FILE")"
  printf '%s %s\n' "$(config_hash "$1")" "$2" >>"$TRUST_FILE"
}

trust_owner() { # <host/owner>
  local tmp
  mkdir -p "$(dirname "$USER_CONFIG")"
  tmp="$(mktemp)"
  { if [[ -f "$USER_CONFIG" ]]; then cat "$USER_CONFIG"; else printf '{}'; fi; } |
    jq --arg o "$1" '.trust.owners = ((.trust.owners // []) + [$o] | unique)' >"$tmp" &&
    mv "$tmp" "$USER_CONFIG"
}

# repo_config_gate <args>: settles HANDOFF_REPO_CONFIG (trust or ignore) for
# this process and every handoff it starts. Commands that only read or write
# config and history pass through; everything else is gated.
repo_config_gate() {
  local root cfgf owner ans
  case "${HANDOFF_REPO_CONFIG:-}" in
  trust | ignore)
    export HANDOFF_REPO_CONFIG
    return 0
    ;;
  "") ;;
  *)
    echo "error: HANDOFF_REPO_CONFIG must be trust or ignore (got $HANDOFF_REPO_CONFIG)" >&2
    exit 3
    ;;
  esac
  case "${1:-}" in
  config | init | trust | help | -h | --help | update | uninstall | report | status | prices | currency | \
    mark | wait | digest | merge | prune | briefs) return 0 ;;
  esac
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  cfgf="$root/.handoff.json"
  [[ -f "$cfgf" ]] || return 0
  owner="$(repo_origin_owner "$root")"
  if [[ -z "$owner" ]] || owner_is_mine "$owner" ||
    grep -qs "^$(config_hash "$cfgf") " "$TRUST_FILE"; then
    export HANDOFF_REPO_CONFIG=trust
    return 0
  fi
  if [[ -t 0 && -t 2 ]]; then
    cat >&2 <<EOF
This repo's .handoff.json is from $owner, not from you. Its settings choose
which command runs as each worker and which file is sent to the model.
Use this repo's handoff settings?
  y  yes, and remember this exact file (an edit to it asks again)
  a  always: $owner is me, or someone I trust
  n  no, use only my own settings (default)
EOF
    printf '> ' >&2
    read -r ans || ans=""
    case "$ans" in
    y | Y | yes)
      trust_config_file "$cfgf" "$owner"
      export HANDOFF_REPO_CONFIG=trust
      ;;
    a | A | always)
      trust_owner "$owner"
      export HANDOFF_REPO_CONFIG=trust
      ;;
    *)
      echo "using only your own settings for this run" >&2
      export HANDOFF_REPO_CONFIG=ignore
      ;;
    esac
    return 0
  fi
  cat >&2 <<EOF
error: this repo's .handoff.json is from $owner, not from you, and it can choose
the command each worker runs as and the file sent to the model. Ask the user
whether to use it, then rerun:
  yes, remember this file:  handoff trust
  yes, this run only:       HANDOFF_REPO_CONFIG=trust handoff ...
  no, use my own settings:  HANDOFF_REPO_CONFIG=ignore handoff ...
EOF
  exit 3
}

# trust: remember the current .handoff.json as one the user chose to use.
cmd_trust() {
  local root cfgf
  case "${1:-}" in
  -h | --help)
    echo "usage: handoff trust   use this repo's .handoff.json as it is now, from now on"
    return 0
    ;;
  "") ;;
  *)
    echo "error: trust takes no arguments (got: $1)" >&2
    return 3
    ;;
  esac
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "error: not inside a git repository" >&2
    return 3
  }
  cfgf="$root/.handoff.json"
  [[ -f "$cfgf" ]] || {
    echo "error: $cfgf is missing" >&2
    return 3
  }
  trust_config_file "$cfgf" "$(repo_origin_owner "$root")"
  echo "trusted $cfgf as it is now; an edit to it asks again"
}

# config: the only writer of .handoff.json. The TUI offers worker management, so
# the writes have to live here — an interface that edits the config itself is a
# second source of truth, and the design forbids that (principle 2).
#
# A key is never interpolated into a jq program: every filter below is a literal
# from the case, and the value arrives as --arg/--argjson. That is what keeps a
# `handoff config set` from being a jq injection.
cmd_config() {
  local json=0 user=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --user)
      user=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) break ;;
    esac
  done

  local action="${1:-show}"
  [[ $# -gt 0 ]] && shift

  local repo cfg
  if [[ "$user" -eq 1 ]]; then
    # Quota is a fact about an account, so it is written once for the machine and
    # never needs a repository to exist.
    cfg="$QUOTA_USER_CFG"
    repo=""
  else
    repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$repo" ]]; then
      cfg="$repo/.handoff.json"
    else
      # Outside a repository the settings edited are the machine defaults: the
      # file `handoff init` seeds every new repo's .handoff.json from.
      cfg="$QUOTA_USER_CFG"
      user=1
    fi
  fi
  if [[ ! -f "$cfg" ]]; then
    if [[ "$user" -eq 1 && "$action" == "show" ]]; then
      printf '%s\n' "$cfg (none yet; quota.mode defaults to $QUOTA_MODE_DEFAULT)"
      return 0
    fi
    [[ "$user" -eq 1 ]] || {
      echo "error: $cfg is missing; run handoff init first" >&2
      echo "       (a machine-wide quota setting needs no repo: handoff config --user set quota.mode live)" >&2
      exit 3
    }
    mkdir -p "$(dirname "$cfg")" 2>/dev/null &&
      printf '{}\n' >"$cfg" || {
      echo "error: cannot write $cfg" >&2
      exit 3
    }
  fi
  jq -e . "$cfg" >/dev/null 2>&1 || {
    echo "error: $cfg is not valid JSON; fix it before editing it here" >&2
    exit 3
  }

  local written=""

  # The single writer. The result is parsed before it lands, and the file keeps
  # its inode and permissions because the temp file is copied over it, not moved
  # onto it (a 0600 temp would otherwise silence a 0644 config).
  write_cfg() {
    local tmp rc=0
    tmp="$(mktemp "${cfg}.XXXXXX" 2>/dev/null)" || {
      echo "error: cannot write next to $cfg" >&2
      exit 3
    }
    jq "$@" "$cfg" >"$tmp" || rc=$?
    if [[ "$rc" -eq 0 ]] && jq -e . "$tmp" >/dev/null 2>&1; then
      cat "$tmp" >"$cfg"
      rm -f "$tmp"
    else
      rm -f "$tmp"
      echo "error: could not update $cfg (jq exit $rc)" >&2
      exit 3
    fi
  }

  number() {
    [[ "$1" =~ ^[0-9]+([.][0-9]+)?$ ]] || {
      echo "error: $2 needs a number, got: $1" >&2
      exit 3
    }
    printf '%s' "$1"
  }

  adapter_file() {
    if [[ -f "$SHARE_DIR/workers/$1.sh" ]]; then
      printf '%s' "$SHARE_DIR/workers/$1.sh"
    elif [[ "${HANDOFF_ALLOW_REPO_WORKERS:-0}" == "1" && -f "$repo/.handoff/workers/$1.sh" ]]; then
      printf '%s' "$repo/.handoff/workers/$1.sh"
    fi
  }

  worker_name() {
    [[ "$1" =~ ^[a-z0-9_-]+$ ]] || {
      echo "error: invalid worker name: ${1:-<empty>}" >&2
      exit 3
    }
    [[ -n "$(adapter_file "$1")" ]] || {
      echo "error: no adapter for $1" >&2
      echo "       available: $(cd "$SHARE_DIR/workers" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')" >&2
      exit 3
    }
    printf '%s' "$1"
  }

  case "$action" in
  show)
    if [[ "$json" -eq 1 ]]; then
      jq -c --arg path "$cfg" '{path: $path, config: .}' "$cfg"
    else
      printf '%s\n' "$cfg"
      jq . "$cfg"
    fi
    return 0
    ;;

  set)
    [[ $# -ge 2 ]] || {
      echo "error: handoff config set needs a key and a value" >&2
      exit 3
    }
    local key="$1" value="$2"
    if [[ "$user" -eq 1 ]]; then
      # branch_prefix names branches in one repository; everything else this
      # command writes is a fact about the machine (or the account).
      case "$key" in
      branch_prefix)
        echo "error: $key describes one repo; set it in $repo/.handoff.json" >&2
        exit 3
        ;;
      esac
    fi
    case "$key" in
    default_worker)
      value="$(worker_name "$value")"
      write_cfg --arg v "$value" '.default_worker = $v'
      ;;
    branch_prefix)
      write_cfg --arg v "$value" '.branch_prefix = $v'
      ;;
    forbidden | refuse_if_exists)
      # A list of paths, comma or space separated. It describes one repository
      # (a prefix match against the worker's writes), so it never travels in the
      # machine file. An empty value restores the shipped default instead of
      # leaving nothing protected.
      [[ "$user" -eq 1 ]] && {
        echo "error: $key describes one repo; set it in <repo>/.handoff.json" >&2
        exit 3
      }
      case "$value" in
      /*)
        echo "error: $key takes paths relative to the repo root, got: $value" >&2
        exit 3
        ;;
      esac
      if [[ -z "$value" ]]; then
        if [[ "$key" == "forbidden" ]]; then
          write_cfg '.forbidden = [".handoff.json"]'
        else
          write_cfg '.refuse_if_exists = []'
        fi
      else
        write_cfg --arg k "$key" --arg v "$value" '
          ($v | gsub("[;,]" ; " ") | split(" ")
           | map(gsub("^ +| +$"; ""))
           | map(select(length > 0))) as $paths
          | .[$k] = $paths'
      fi
      ;;
    timeouts.worker)
      write_cfg --argjson v "$(number "$value" timeouts.worker)" '.timeouts.worker = $v'
      ;;
    timeouts.models.*)
      # A slow local model needs a limit of its own; 0 means no wall-clock one.
      local tmodel="${key#timeouts.models.}"
      [[ -n "$tmodel" ]] || {
        echo "error: timeouts.models.<model> needs a model id" >&2
        exit 3
      }
      # `default` drops the model's own limit, and the empty groups above it.
      if [[ "$value" == "default" ]]; then
        write_cfg --arg m "$tmodel" '
          del(.timeouts.models[$m])
          | if (.timeouts.models // {}) == {} then del(.timeouts.models) else . end
          | if (.timeouts // {}) == {} then del(.timeouts) else . end'
      else
        write_cfg --arg m "$tmodel" --argjson v "$(number "$value" "$key")" \
          '.timeouts.models = ((.timeouts.models // {}) + {($m): $v})'
      fi
      ;;
    timeouts.accept)
      write_cfg --argjson v "$(number "$value" timeouts.accept)" '.timeouts.accept = $v'
      ;;
    continue.rounds)
      write_cfg --argjson v "$(number "$value" continue.rounds)" '.continue.rounds = $v'
      ;;
    continue.budget)
      write_cfg --argjson v "$(number "$value" continue.budget)" '.continue.budget = $v'
      ;;
    warnings.files)
      write_cfg --argjson v "$(number "$value" warnings.files)" '.warnings.files = $v'
      ;;
    warnings.cache_read_tokens)
      write_cfg --argjson v "$(number "$value" warnings.cache_read_tokens)" '.warnings.cache_read_tokens = $v'
      ;;
    preflight.max_lines)
      write_cfg --argjson v "$(number "$value" preflight.max_lines)" '.preflight.max_lines = $v'
      ;;
    preflight.max_read_only)
      write_cfg --argjson v "$(number "$value" preflight.max_read_only)" '.preflight.max_read_only = $v'
      ;;
    credits.*.monthly_usd | credits.*.used_usd | credits.*.reset_day | credits.*.note)
      # An allowance describes the account, so it is written once per machine and
      # never in a repo's config.
      [[ "$user" -eq 1 ]] || {
        echo "error: $key describes your account, not this repo" >&2
        echo "       write it once per machine: handoff config --user set $key <value>" >&2
        exit 3
      }
      local cremain="${key#credits.}"
      local cfield="${key##*.}"
      local cname="${cremain%.*}"
      [[ "$cname" =~ ^[A-Za-z0-9_.:-]+$ ]] || {
        echo "error: invalid credits key: $cname" >&2
        exit 3
      }
      if [[ -z "$value" ]]; then
        write_cfg --arg k "$cname" --arg f "$cfield" 'del(.credits[$k][$f])'
      elif [[ "$cfield" == "note" ]]; then
        write_cfg --arg k "$cname" --arg v "$value" \
          '.credits = ((.credits // {}) + {($k): ((.credits[$k] // {}) + {note: $v})})'
      elif [[ "$cfield" == "reset_day" ]]; then
        local rday
        rday="$(number "$value" "credits.$cname.reset_day")"
        if ((rday < 1 || rday > 28)); then
          echo "error: credits.$cname.reset_day must be 1 to 28 (found $value)" >&2
          exit 3
        fi
        write_cfg --arg k "$cname" --argjson v "$rday" \
          '.credits = ((.credits // {}) + {($k): ((.credits[$k] // {}) + {reset_day: $v})})'
      elif [[ "$cfield" == "used_usd" ]]; then
        # Stamped on the way in: a hand-entered figure is only as good as its date,
        # and the UI shows the age rather than pretending it is live.
        write_cfg --arg k "$cname" \
          --argjson v "$(number "$value" "credits.$cname.used_usd")" \
          --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
          '.credits = ((.credits // {}) + {($k): ((.credits[$k] // {}) + {used_usd: $v, used_at: $at})})'
      else
        write_cfg --arg k "$cname" --arg f "$cfield" \
          --argjson v "$(number "$value" "credits.$cname.$cfield")" \
          '.credits = ((.credits // {}) + {($k): ((.credits[$k] // {}) + {($f): $v})})'
      fi
      ;;
    routing.*)
      # Which worker (and model) a brief of one category runs on. A repo may
      # route its own categories, so this key travels either way.
      local rcat="${key#routing.}"
      [[ "$rcat" =~ ^[a-z0-9_-]+$ ]] || {
        echo "error: invalid category: ${rcat:-<empty>}" >&2
        exit 3
      }
      if [[ -z "$value" ]]; then
        write_cfg --arg c "$rcat" 'del(.routing[$c])'
      else
        # worker or worker:model; an opencode id carries a "/", so the model
        # half is wider than a worker name.
        [[ "$value" =~ ^[a-z0-9_-]+(:[A-Za-z0-9._:/@+-]+)?$ ]] || {
          echo "error: routing takes worker or worker:model, got: $value" >&2
          exit 3
        }
        write_cfg --arg c "$rcat" --arg v "$value" \
          '.routing = ((.routing // {}) + {($c): $v})'
      fi
      ;;
    setup.completed_at)
      # The one mark the wizard leaves: this machine has been through it once,
      # so the first run of `handoff` opens the interface instead of the wizard.
      [[ "$user" -eq 1 ]] || {
        echo "error: setup is a fact about this machine; add --user" >&2
        exit 3
      }
      write_cfg --arg v "$value" '.setup = ((.setup // {}) + {completed_at: $v})'
      ;;
    prices.*.in | prices.*.out | prices.*.cache_read)
      # A price is a fact about a model, typed once by the person paying: nothing
      # here fetches or ships one, so the day it was typed travels with it and the
      # table shows its age.
      [[ "$user" -eq 1 ]] || {
        echo "error: $key is a price for this machine; add --user" >&2
        exit 3
      }
      local prest="${key#prices.}"
      local pfield="${key##*.}"
      local pname="${prest%.*}"
      [[ "$pname" =~ ^[A-Za-z0-9._:/-]+$ ]] || {
        echo "error: invalid model name in a prices key: ${pname:-<empty>}" >&2
        exit 3
      }
      if [[ -z "$value" ]]; then
        write_cfg --arg k "$pname" --arg f "$pfield" 'del(.prices[$k][$f])'
      else
        write_cfg --arg k "$pname" --arg f "$pfield" \
          --argjson v "$(number "$value" "$key")" --arg at "$(date -u +%Y-%m-%d)" \
          '.prices = ((.prices // {}) + {($k): ((.prices[$k] // {})
             + {($f): $v, unit: "usd_per_mtok", as_of: $at})})'
      fi
      ;;
    currency.code)
      [[ "$user" -eq 1 ]] || {
        echo "error: currency is a display setting for this machine; add --user" >&2
        exit 3
      }
      local ccode="${value^^}"
      [[ "$ccode" =~ ^[A-Z]{3}$ ]] || {
        echo "error: currency.code takes a three-letter code, got: $value" >&2
        exit 3
      }
      if [[ "$ccode" == "USD" ]]; then
        # USD is the unit prices are in, so it needs no rate.
        # Inside the assignment the context is the currency object, so the keys
        # are del(.per_usd), not del(.currency.per_usd): the second form deletes
        # nothing and leaves a stale rate behind.
        write_cfg '.currency = (((.currency // {}) + {code: "USD"}) | del(.per_usd, .rate_at, .source))'
      else
        write_cfg --arg c "$ccode" '.currency = ((.currency // {}) + {code: $c})'
      fi
      ;;
    currency.source)
      # "typed" or "ecb": a fetched rate and a number you chose are not the same
      # fact, and the table says which one it is showing.
      [[ "$user" -eq 1 ]] || {
        echo "error: currency is a display setting for this machine; add --user" >&2
        exit 3
      }
      case "$value" in
      typed | ecb) write_cfg --arg v "$value" '.currency = ((.currency // {}) + {source: $v})' ;;
      "")
        write_cfg 'del(.currency.source)'
        ;;
      *)
        echo "error: currency.source takes typed or ecb, got: $value" >&2
        exit 3
        ;;
      esac
      ;;
    currency.per_usd)
      [[ "$user" -eq 1 ]] || {
        echo "error: currency is a display setting for this machine; add --user" >&2
        exit 3
      }
      local crate
      crate="$(number "$value" currency.per_usd)"
      [[ "$crate" =~ ^[1-9][0-9]*([.][0-9]+)?$ || "$crate" =~ ^0[.][0-9]*[1-9][0-9]*$ ]] || {
        echo "error: currency.per_usd must be greater than zero, got: $value" >&2
        exit 3
      }
      write_cfg --argjson v "$crate" --arg at "$(date -u +%Y-%m-%d)" \
        '.currency = ((.currency // {}) + {per_usd: $v, rate_at: $at})'
      ;;
    quota.mode)
      case "$value" in
      local | live) write_cfg --arg v "$value" '.quota.mode = $v' ;;
      *)
        echo "error: quota.mode takes local or live, got: $value" >&2
        exit 3
        ;;
      esac
      ;;
    quota.ttl)
      write_cfg --argjson v "$(number "$value" quota.ttl)" '.quota.ttl = $v'
      ;;
    quota.colab_units)
      # The plan's monthly compute units, which Google does not publish: the bar's 100%.
      write_cfg --argjson v "$(number "$value" quota.colab_units)" '.quota.colab_units = $v'
      ;;
    models.free_only)
      # Whether the picker offers only the free models. A machine setting: it
      # travels in the user file, and reads the same with or without --user.
      case "$value" in
      true | 1 | on) write_cfg '.models = ((.models // {}) + {free_only: true})' ;;
      false | 0 | off) write_cfg '.models = ((.models // {}) + {free_only: false})' ;;
      *)
        echo "error: models.free_only takes true or false, got: $value" >&2
        exit 3
        ;;
      esac
      ;;
    session.hint)
      # Whether the plugin's SessionStart hook tells Claude to plan and
      # delegate through handoff. A machine setting: one answer per person.
      [[ "$user" -eq 1 ]] || {
        echo "error: session.hint is a setting for this machine; add --user" >&2
        exit 3
      }
      case "$value" in
      true | 1 | on) write_cfg '.session = ((.session // {}) + {hint: true})' ;;
      false | 0 | off) write_cfg '.session = ((.session // {}) + {hint: false})' ;;
      *)
        echo "error: session.hint takes true or false, got: $value" >&2
        exit 3
        ;;
      esac
      ;;
    ui.theme)
      # The management interface's colours: a machine setting, like the hint.
      [[ "$user" -eq 1 ]] || {
        echo "error: ui.theme is a setting for this machine; add --user" >&2
        exit 3
      }
      # The names live in the interface (lib/tui/style.py THEMES); it draws an
      # unknown one as default, so this only refuses what cannot be a name.
      [[ "$value" =~ ^[a-z0-9][a-z0-9-]*$ ]] || {
        echo "error: ui.theme takes a theme name such as default, gruvbox-dark or mono, got: $value" >&2
        exit 3
      }
      write_cfg --arg v "$value" '.ui = ((.ui // {}) + {theme: $v})'

      ;;
    ui.background)
      # Whether a named theme paints its own background or keeps the terminal's.
      [[ "$user" -eq 1 ]] || {
        echo "error: ui.background is a setting for this machine; add --user" >&2
        exit 3
      }
      case "$value" in
      theme | terminal) write_cfg --arg v "$value" '.ui = ((.ui // {}) + {background: $v})' ;;
      *)
        echo "error: ui.background takes theme or terminal, got: $value" >&2
        exit 3
        ;;
      esac
      ;;
    models.presets)
      # The pinned list the picker shows: comma-separated, each entry a bare
      # worker (its configured model) or worker:model. An empty value deletes
      # the key, so the shipped list returns.
      if [[ -z "$value" ]]; then
        write_cfg 'del(.models.presets)'
      else
        local -a parts=() objs=()
        local one bad="" pworker pmodel
        IFS=, read -r -a parts <<<"$value"
        for one in ${parts[@]+"${parts[@]}"}; do
          one="${one#"${one%%[![:space:]]*}"}"
          one="${one%"${one##*[![:space:]]}"}"
          if [[ "$one" == *:* ]]; then
            pworker="${one%%:*}"
            pmodel="${one#*:}"
            [[ "$pworker" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] &&
              [[ "$pmodel" =~ ^[A-Za-z0-9][A-Za-z0-9._:/-]*$ ]] || bad="${one:-<empty>}"
          else
            pworker="$one"
            pmodel=""
            [[ "$pworker" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || bad="${one:-<empty>}"
          fi
          [[ -n "$bad" ]] && break
          objs+=("$(jq -nc --arg l "$one" --arg w "$pworker" --arg m "$pmodel" \
            '{label: $l, worker: $w, model: $m}')")
        done
        [[ -z "$bad" ]] || {
          echo "error: not a preset: $bad" >&2
          echo "       an entry is a worker, or worker:model; separate several with commas" >&2
          exit 3
        }
        write_cfg --argjson v \
          "$(printf '%s\n' ${objs[@]+"${objs[@]}"} | jq -s .)" \
          '.models = ((.models // {}) + {presets: $v})'
      fi
      ;;
    workers.*.models | workers.*.default | workers.*.model | workers.*.command | \
      workers.*.provider | workers.*.effort | \
      workers.*.max_turns | workers.*.max_price | workers.*.max_tokens | \
      workers.*.enabled | workers.*.slim)
      # Three declarations, not one: under `set -u`, `local a=.. b=$a` expands
      # $a while the local is still unset, and the command dies.
      local rest="${key#workers.}"
      local field="${key##*.}"
      local name="${rest%.*}"
      name="$(worker_name "$name")"
      case "$field" in
      max_turns | max_price | max_tokens)
        write_cfg --arg w "$name" --arg f "$field" \
          --argjson v "$(number "$value" "workers.$name.$field")" \
          '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {($f): $v})})'
        ;;
      enabled)
        case "$value" in
        true)
          write_cfg --arg w "$name" 'del(.workers[$w].enabled)'
          ;;
        false)
          write_cfg --arg w "$name" \
            '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {enabled: false})})'
          ;;
        *)
          echo "error: enabled takes true or false, got: $value" >&2
          exit 3
          ;;
        esac
        ;;
      slim)
        # vibe only: fewer tools and a short system prompt on a new session.
        case "$value" in
        true)
          write_cfg --arg w "$name" \
            '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {slim: true})})'
          ;;
        false)
          write_cfg --arg w "$name" 'del(.workers[$w].slim)'
          ;;
        *)
          echo "error: slim takes true or false, got: $value" >&2
          exit 3
          ;;
        esac
        ;;
      model | default)
        # The key is `default` (which model this worker uses when a run names
        # none). It was called `model`, and a config may still say so: the old
        # spelling is accepted and writes the new one, so a script or an older
        # TUI keeps working and the file converges on one name.
        if [[ -z "$value" ]]; then
          write_cfg --arg w "$name" 'del(.workers[$w].default, .workers[$w].model)'
        else
          write_cfg --arg w "$name" --arg v "$value" '
            .workers = ((.workers // {}) + {($w): (((.workers[$w] // {}) + {default: $v}) | del(.model))})'
        fi
        ;;
      models)
        # The set to choose from: one worker CLI often has several useful models
        # (opencode and vibe in particular), and a run picks one with --model.
        # Comma or space separated, like `forbidden`; empty clears the set.
        if [[ -z "$value" ]]; then
          write_cfg --arg w "$name" 'del(.workers[$w].models)'
        else
          # Commas separate ids, and nothing else does: a model id is one token,
          # so "two words" is a typo to refuse rather than three models to guess
          # at. (Unlike `forbidden`, which takes paths that may contain nothing
          # but still reads a space as a separator.)
          local bad="" one
          local -a ids=()
          IFS=, read -r -a ids <<<"$value"
          for one in ${ids[@]+"${ids[@]}"}; do
            one="${one#"${one%%[![:space:]]*}"}"
            one="${one%"${one##*[![:space:]]}"}"
            [[ "$one" =~ ^[A-Za-z0-9][A-Za-z0-9._:/-]*$ ]] || bad="${one:-<empty>}"
          done
          [[ -z "$bad" ]] || {
            echo "error: not a model id: $bad" >&2
            echo "       an id is one token, with no spaces; separate several with commas" >&2
            exit 3
          }
          write_cfg --arg w "$name" --arg v "$value" '
            ($v | split(",") | map(gsub("^ +| +$"; ""))
             | map(select(length > 0))) as $ids
            | .workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {models: $ids})})'
        fi
        ;;
      *)
        # An empty value clears the key, so the adapter's own default returns.
        if [[ -z "$value" ]]; then
          write_cfg --arg w "$name" --arg f "$field" 'del(.workers[$w][$f])'
        else
          write_cfg --arg w "$name" --arg f "$field" --arg v "$value" \
            '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {($f): $v})})'
        fi
        ;;
      esac
      ;;
    *)
      echo "error: unknown key: $key" >&2
      echo "       keys: default_worker, branch_prefix, forbidden, refuse_if_exists," >&2
      echo "             timeouts.worker, timeouts.accept, timeouts.models.<model>," >&2
      echo "             continue.rounds, continue.budget, warnings.files," >&2
      echo "             warnings.cache_read_tokens, preflight.max_lines," >&2
      echo "             preflight.max_read_only, quota.mode, quota.ttl, quota.colab_units," >&2
      echo "             models.free_only (true or false), models.presets" >&2
      echo "               (worker or worker:model, comma separated)," >&2
      echo "             setup.completed_at (--user), session.hint (--user, true or false)," >&2
      echo "             ui.theme (--user: a theme name, see the setup screen)," >&2
      echo "             ui.background (--user: theme or terminal)," >&2
      echo "             prices.<model>.{in,out,cache_read} (--user, usd per Mtok)," >&2
      echo "             currency.code, currency.per_usd (--user)," >&2
      echo "             credits.<worker|provider>.{monthly_usd,used_usd,reset_day,note}" >&2
      echo "             workers.<name>.models (ids, comma separated)" >&2
      echo "             workers.<name>.default (model, also accepted as .model)," >&2
      echo "             routing.<category> (worker or worker:model)," >&2
      echo "             workers.<name>.{command,provider,effort,max_turns,max_price,enabled,slim}" >&2
      exit 3
      ;;
    esac
    written="$key = ${value:-<cleared>}"
    ;;

  add-worker)
    [[ $# -ge 1 ]] || {
      echo "error: handoff config add-worker needs a worker name" >&2
      exit 3
    }
    local name model="" models="" command="" provider="" effort="" enabled=true
    name="$(worker_name "$1")"
    shift
    while [[ $# -gt 0 ]]; do
      case "$1" in
      --default | --model)
        # --model is the old name for this flag; both write the `default` key.
        model="${2:?--default needs a value}"
        shift 2
        ;;
      --models)
        models="${2:?--models needs a comma-separated list}"
        shift 2
        ;;
      --command)
        command="${2:?--command needs a value}"
        shift 2
        ;;
      --provider)
        provider="${2:?--provider needs a value}"
        shift 2
        ;;
      --effort)
        effort="${2:?--effort needs a value}"
        shift 2
        ;;
      --disabled)
        enabled=false
        shift
        ;;
      *)
        echo "error: add-worker takes --default (--model), --models, --command, --provider, --effort, --disabled (got: $1)" >&2
        exit 3
        ;;
      esac
    done
    local patch
    patch="$(jq -nc --arg m "$model" --arg ms "$models" --arg c "$command" \
      --arg p "$provider" --arg e "$effort" --argjson en "$enabled" '
        (if $m != "" then {default: $m} else {} end)
        + (if $ms != ""
           then {models: ($ms | split(",") | map(gsub("^ +| +$"; ""))
                          | map(select(length > 0)))}
           else {} end)
        + (if $c != "" then {command: $c} else {} end)
        + (if $p != "" then {provider: $p} else {} end)
        + (if $e != "" then {effort: $e} else {} end)
        + (if $en then {} else {enabled: false} end)')"
    # Merging, not replacing: re-adding a configured worker must not wipe the
    # model it already had.
    write_cfg --arg w "$name" --argjson patch "$patch" \
      '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + $patch)})'
    written="$name added"
    ;;

  remove-worker)
    [[ $# -ge 1 ]] || {
      echo "error: handoff config remove-worker needs a worker name" >&2
      exit 3
    }
    local name="${1}"
    [[ "$name" =~ ^[a-z0-9_-]+$ ]] || {
      echo "error: invalid worker name: $name" >&2
      exit 3
    }
    local dw
    dw="$(jq -r '.default_worker // empty' "$cfg")"
    write_cfg --arg w "$name" 'del(.workers[$w])'
    written="$name removed from the config"
    if [[ "$dw" == "$name" ]]; then
      written="$written (it is still default_worker; the adapter's own defaults apply)"
    fi
    ;;

  enable | disable)
    [[ $# -ge 1 ]] || {
      echo "error: handoff config $action needs a worker name" >&2
      exit 3
    }
    local name
    name="$(worker_name "$1")"
    if [[ "$action" == "enable" ]]; then
      write_cfg --arg w "$name" 'del(.workers[$w].enabled)'
      written="$name enabled"
    else
      write_cfg --arg w "$name" \
        '.workers = ((.workers // {}) + {($w): ((.workers[$w] // {}) + {enabled: false})})'
      written="$name disabled"
    fi
    ;;

  *)
    echo "error: unknown config action: $action" >&2
    echo "       actions: show, set <key> <value>, add-worker <name>, remove-worker <name>," >&2
    echo "                enable <name>, disable <name>" >&2
    exit 3
    ;;
  esac

  if [[ "$json" -eq 1 ]]; then
    jq -nc --arg config "$cfg" --arg action "$action" --arg detail "$written" \
      '{ok: true, config: $config, action: $action, detail: $detail}'
  else
    printf '%s: %s\n' "$cfg" "$written"
  fi
}
