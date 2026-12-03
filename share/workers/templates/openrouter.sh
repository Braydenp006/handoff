# openrouter — any model OpenRouter serves, driven by the opencode CLI.
#
# A provider is not a worker: something has to own the agent loop. This preset
# reuses the opencode adapter, which is verified end to end, so only the provider
# name and the default model differ. Put the key where opencode reads it
# (`opencode auth login`, or OPENROUTER_API_KEY), not here.
#
#   endpoint  https://openrouter.ai/api/v1   (OpenAI-compatible)
#   key       OPENROUTER_API_KEY
#   models    <vendor>/<model>, e.g. anthropic/claude-sonnet-4.5, deepseek/deepseek-chat

source "${WORKER_DIR}/opencode.sh"

# Keep the delegated implementation, then shadow it.
eval "$(declare -f adapter_args | sed '1s/^adapter_args/opencode_adapter_args/')"

PRESET_MODEL="openrouter/anthropic/claude-sonnet-4.5"

adapter_provider="openrouter"

adapter_args() {
  local had="$MODEL"
  [[ -n "$MODEL" ]] || MODEL="$PRESET_MODEL"
  opencode_adapter_args "$@"
  local rc=$?
  MODEL="$had"
  return $rc
}
