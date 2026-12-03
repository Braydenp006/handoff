# grok — xAI's models, driven by the opencode CLI (there is no xAI coding CLI to
# wrap). Same shape as the openrouter preset: the loop, the flags and the event
# parsing come from the verified opencode adapter.
#
#   endpoint  https://api.x.ai/v1   (OpenAI-compatible)
#   key       XAI_API_KEY
#   models    grok-4, grok-code-fast-1
#
# If xAI ships a first-party CLI later, it is a new adapter from _template.sh,
# not a preset: a CLI has its own flags and output format.

source "${WORKER_DIR}/opencode.sh"

eval "$(declare -f adapter_args | sed '1s/^adapter_args/opencode_adapter_args/')"

PRESET_MODEL="xai/grok-code-fast-1"

adapter_provider="xai"

adapter_args() {
  local had="$MODEL"
  [[ -n "$MODEL" ]] || MODEL="$PRESET_MODEL"
  opencode_adapter_args "$@"
  local rc=$?
  MODEL="$had"
  return $rc
}
