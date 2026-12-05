# Handoff — Additional AI Worker Integration

## Objective

Expand Handoff's available worker pool by investigating and potentially integrating several free models available through OpenCode.

These models should complement the existing worker ecosystem rather than replace the primary high-quality models.

All new integrations must be evaluated using Handoff's benchmark suite before being promoted to regular worker status.

## 1. Candidate Models

### Nemotron 3.5 Super VL Free
**Primary potential role: Multimodal / Visual reasoning worker**

Potential applications:
- Screenshot analysis and visual debugging.
- Understanding application interfaces and UI issues.
- Reading architecture diagrams and visual documentation.
- General coding and repository analysis.
- Code review and debugging.

This model should not be restricted to vision-only tasks. Benchmark its general coding and agentic capabilities as well.

### Hy4 Flash Free
**Primary potential role: Fast implementation worker**

Potential applications:
- Smaller coding tasks.
- Independent implementation assignments.
- Bug fixes.
- Test generation.
- Parallel development tasks.

Investigate its large context window and potential suitability for repository-level tasks.

### MiMo-V2.6-Flash Free
**Primary potential role: General-purpose coding worker**

Potential applications:
- Multi-file implementation.
- Code generation.
- Test writing.
- Documentation.
- General repository analysis.

Evaluate its reliability on tasks requiring multiple files and more complex reasoning.

### DeepSeek Flash Free (OpenCode)
**Primary potential role: Cost-efficient coding worker**

Potential applications:
- General implementation tasks.
- Debugging.
- Test generation.
- Independent parallel assignments.
- Secondary coding and review tasks.

Important: Distinguish this free endpoint from DeepSeek 1017. Do not assume they use the same model checkpoint or have equivalent performance.

## 2. Initial Worker Architecture

Maintain the existing high-quality models as the primary workers.

Introduce the new models as an additional experimental tier:

| Worker | Intended responsibility |
|---|---|
| DeepSeek 1017 | Complex reasoning and high-quality implementation |
| Nemotron 3.5 Super VL | Visual reasoning and general coding |
| Hy4 Flash | Fast implementation and smaller tasks |
| MiMo-V2.6-Flash | General coding and multi-file implementation |
| DeepSeek Flash Free | Cost-efficient coding and parallel work |

These are initial role hypotheses, not permanent routing restrictions.

## 3. Benchmark Requirements

Every candidate must be evaluated using the same benchmark tasks and verification procedures.

Measure:
- Task completion rate.
- First-attempt success rate.
- Test pass rate.
- Regressions introduced.
- Code quality.
- Token consumption.
- Execution time.
- Retry frequency.

Compare results against DeepSeek 1017 as the existing quality baseline.

Do not promote a model simply because it is free or fast.

## 4. Next Investigation: OmniRoute and Specialized Models

Before expanding the worker pool further, investigate OmniRoute and alternative model-routing solutions.

Research should cover:

- What OmniRoute offers and how it routes between models.
- Whether it can integrate with Handoff's existing architecture.
- Whether it provides access to additional model providers.
- Whether it supports specialized model selection based on task requirements.
- Whether integrating it would duplicate functionality already implemented by Handoff.
- API compatibility, pricing, reliability and rate limits.

Also investigate other specialized models that could provide meaningful capabilities beyond conventional coding models.

Potential categories:
- Visual reasoning and screenshot analysis.
- Code review and security auditing.
- Repository-level reasoning.
- Research and information gathering.
- Fast, inexpensive implementation.
- Testing and debugging.

## 5. Implementation Principles

1. Preserve Handoff's existing worker architecture.
2. Avoid hardcoding model capabilities without benchmark evidence.
3. Keep provider integrations modular.
4. Make new workers optional.
5. Preserve existing Claude plugin functionality.
6. Avoid adding unnecessary dependencies or routing complexity.
7. Prefer measurable improvements over simply increasing the number of supported models.

## Expected Outcome

An expanded, benchmark-driven worker ecosystem where Handoff can assign work to models based on demonstrated capabilities, reliability, speed and cost.

The goal is not to support the most models possible. It is to identify the best model for each type of work.
