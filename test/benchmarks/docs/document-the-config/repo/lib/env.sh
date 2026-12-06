# Where a setting's value comes from, highest first:
#
#   1. the flag typed on the command line
#   2. the environment variable named in lib/options.sh
#   3. a "setting=value" line in the config file
#   4. the built-in value in lib/defaults.sh
#
# Nothing outside this file decides that order.

appctl_default() { # <setting>
  local var="APPCTL_DEFAULTS_${1^^}"
  printf '%s' "${!var-}"
}

appctl_config_value() { # <path> <setting>
  local path="$1" setting="$2" line key value
  [[ -f "$path" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key//[[:space:]]/}"
    while [[ "$value" == [[:space:]]* ]]; do value="${value#?}"; done
    if [[ "$key" == "$setting" ]]; then
      printf '%s' "$value"
      return 0
    fi
  done < "$path"
}

appctl_config_path() {
  local path=""
  path="$(appctl_env_value config APPCTL_CONFIG)"
  [[ -n "$path" ]] || path="$(appctl_default config)"
  printf '%s' "$path"
}

appctl_env_value() { # <setting> <variable>
  [[ -n "${!2-}" ]] && printf '%s' "${!2}"
}

appctl_value() { # <path> <setting> <variable>
  local path="$1" setting="$2" variable="$3" value=""
  if [[ -n "${flag_seen[$setting]:-}" ]]; then
    printf '%s' "${flag_value[$setting]}"
    return 0
  fi
  value="$(appctl_env_value "$setting" "$variable")"
  if [[ -n "$value" ]]; then
    printf '%s' "$value"
    return 0
  fi
  value="$(appctl_config_value "$path" "$setting")"
  if [[ -n "$value" ]]; then
    printf '%s' "$value"
    return 0
  fi
  appctl_default "$setting"
}

appctl_resolve() { # <path> <setting>...
  local path="$1" setting
  shift
  for setting in "$@"; do
    printf '%s=%s\n' "$setting" "$(appctl_value "$path" "$setting" "${setting_env[$setting]}")"
  done
}

appctl_setting() { # <resolved text> <setting>
  local line
  while IFS= read -r line; do
    [[ "${line%%=*}" == "$2" ]] && { printf '%s' "${line#*=}"; return 0; }
  done <<< "$1"
}
