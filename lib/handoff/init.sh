#!/usr/bin/env bash
# init.sh — `handoff init`: a starter .handoff.json and the ignore rule
#
# Sourced by bin/handoff; defines functions only, runs nothing.
cmd_init() {
  local force=0 json=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --force)
      force=1
      shift
      ;;
    --json)
      json=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: init takes --force, --json and --help only (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "error: run handoff init inside a git repository" >&2
    exit 3
  }

  local cfg="$repo/.handoff.json" gi="$repo/.gitignore"
  local -a created=() kept=()

  if [[ -f "$cfg" && "$force" -eq 0 ]]; then
    kept+=(".handoff.json exists; left it alone (--force replaces it)")
  else
    # Scaffold every adapter that ships here, so a new provider costs a new file
    # and nothing else. The default is the first adapter whose binary is on PATH.
    local w map="{}" picked="" f
    for f in "$SHARE_DIR"/workers/*.sh; do
      [[ -f "$f" ]] || continue
      w="$(basename "$f" .sh)"
      map="$(jq -c --arg w "$w" '. + {($w): {}}' <<<"$map")"
      if [[ -z "$picked" ]] && command -v "$w" >/dev/null 2>&1; then picked="$w"; fi
    done
    [[ -n "$picked" ]] || picked="agy"
    if jq -e '.vibe' <<<"$map" >/dev/null 2>&1; then
      map="$(jq -c '.vibe = {max_turns: 20, max_price: 0.5}' <<<"$map")"
    fi

    local tmp="$cfg.tmp.$$"
    jq -n --arg dw "$picked" --argjson w "$map" '{
      forbidden: [".handoff.json"],
      refuse_if_exists: [".env"],
      allow_refuse_env: "HANDOFF_ALLOW_DATA",
      branch_prefix: "handoff/",
      default_worker: $dw,
      workers: $w,
      timeouts: {worker: 420, accept: 600},
      continue: {rounds: 0},
      warnings: {files: 25, cache_read_tokens: 1000000},
      preflight: {max_lines: 30, max_read_only: 12}
    }' >"$tmp"
    mv "$tmp" "$cfg"
    created+=(".handoff.json (default_worker: $picked)")
  fi

  if [[ -f "$gi" ]] && grep -qE '^[[:space:]]*\.handoff/?[[:space:]]*$' "$gi"; then
    kept+=(".gitignore already ignores .handoff/")
  else
    if [[ -f "$gi" && -s "$gi" && "$(tail -c1 "$gi" | wc -l)" -eq 0 ]]; then
      printf '\n' >>"$gi"
    fi
    printf '.handoff/\n' >>"$gi"
    created+=(".gitignore ignores .handoff/")
  fi

  mkdir -p "$repo/.handoff"

  if [[ "$json" -eq 1 ]]; then
    jq -n --arg repo "$repo" --arg config "$cfg" \
      --argjson created "$(json_lines "${created[@]}")" \
      --argjson kept "$(json_lines "${kept[@]}")" \
      '{repo: $repo, config: $config, created: $created, kept: $kept}'
  else
    printf 'handoff init\n'
    local line
    for line in "${created[@]}"; do printf '  wrote   %s\n' "$line"; done
    for line in "${kept[@]}"; do printf '  kept    %s\n' "$line"; done
    printf '\nnext:\n'
    printf '  1. add the code the worker must never touch to forbidden[] in .handoff.json\n'
    printf '  2. write a brief with Scope:, Read only:, Acceptance: (see examples/task.md)\n'
    printf '  3. handoff doctor        then   handoff .handoff/task.md\n'
    printf '\nworkers: one file per CLI in %s; drop a new one there to add a provider\n' \
      "${SHARE_DIR#"$(dirname "$BIN_DIR")"/}/workers"
    printf '\nmachine: the CLIs, models and allowances that are yours live in one\n'
    printf 'file, not in this repo: handoff config --user   (%s)\n' \
      "default_worker, workers.*, quota.*, credits.*"
  fi
}
