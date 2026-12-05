# Handoff Architecture Decision: Agent Workers vs Model Workers

## Decision

Preserve existing agent-worker integrations while introducing OmniRoute as an additional model-provider backend.

### Existing agent workers

- AgY
- Vibe
- GitHub Copilot

These must retain their existing worker adapters and native execution capabilities.

Do not migrate them into OmniRoute simply because OmniRoute supports some of their underlying model providers.

### New model workers

Introduce a model-worker adapter that can dispatch requests through OmniRoute's OpenAI-compatible API.

This should support:
- Explicit provider/model selection.
- Model catalog discovery.
- Capability metadata.
- Streaming and tool calling where supported.
- Usage and cost tracking where available.
- Fallback handling.
- Benchmark integration.

### GitHub Copilot

Investigate OmniRoute's GitHub Copilot provider integration.

Determine whether it provides model inference only or can also invoke the complete Copilot coding-agent workflow.

Do not replace the existing Copilot worker unless feature parity is demonstrated.

### Architectural requirements

1. Agent workers and model workers must share Handoff's orchestration interface.
2. Provider integrations must remain separate from worker implementations.
3. Avoid duplicate authentication and provider management where OmniRoute already handles it.
4. Preserve existing Git isolation, validation, worker lifecycle and usage tracking.
5. Benchmark agent workers and model workers independently as well as comparatively.

## Goal

Handoff should support both complete coding agents and individual models as workers, without tying its orchestration architecture to any particular provider or agent framework.
