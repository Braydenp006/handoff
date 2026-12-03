# meta — Llama models. Meta ships no coding CLI, so the route is a local runtime
# or a router; both are reachable through an adapter that already owns a loop.
#
#   local   ollama serve, then model ids like ollama/llama3.3, ollama/qwen2.5-coder:32b
#   hosted  via a router (see openrouter.sh), e.g. meta-llama/llama-3.3-70b-instruct
#
# Local models are slow and weak at tool use: expect more rounds and a lower pass
# rate. That is what handoff-report is for — compare it before trusting it.

source "${WORKER_DIR}/opencode.sh"

eval "$(declare -f adapter_args | sed '1s/^adapter_args/opencode_adapter_args/')"

PRESET_MODEL="ollama/qwen2.5-coder:32b"

adapter_provider="meta"

adapter_args() {
  local had="$MODEL"
  [[ -n "$MODEL" ]] || MODEL="$PRESET_MODEL"
  opencode_adapter_args "$@"
  local rc=$?
  MODEL="$had"
  return $rc
}
