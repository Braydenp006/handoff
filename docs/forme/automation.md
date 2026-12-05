# Handoff Design Proposal: Deterministic Automation & Intelligent Work Delegation

**Status:** Proposed — For architectural discussion  
**Scope:** Handoff orchestration, Python automation, model workers and Claude Code integration

## 1. Objective

Reduce the amount of routine work Claude Code needs to perform by moving suitable responsibilities into deterministic Python automation and inexpensive/free model workers.

The goal is to:

- Reduce Claude token consumption.
- Reduce unnecessary context usage.
- Improve execution speed.
- Increase parallel task throughput.
- Preserve or improve implementation quality.
- Make Handoff more autonomous and efficient.

This should not be achieved by indiscriminately delegating work to weaker models.

The guiding principle is:

**Use Python for deterministic operations, inexpensive models for bounded intelligence tasks, and Claude for decisions requiring deeper reasoning.**

This is an architectural exploration, not authorization to immediately implement every proposed feature.

---

## 2. Proposed Responsibility Separation

Handoff should organize work around three primary layers.

### Layer A: Intelligence

Responsible for reasoning, planning and decisions.

Potential participants:
- Claude Code (primary reasoning and implementation).
- DeepSeek 1017.
- Gemini.
- Grok.
- Other models accessible through OmniRoute.

Responsibilities:
- Architecture decisions.
- Complex task decomposition.
- Difficult implementation.
- Resolving conflicting worker results.
- Critical design decisions.
- Final acceptance decisions.

### Layer B: Deterministic Automation

Implemented primarily in Python.

Responsibilities:
- Repository inspection.
- Git state collection.
- Test execution.
- Linting and formatting.
- File-change tracking.
- Worker lifecycle management.
- Result collection.
- Context generation.
- Benchmark execution.
- Structured reporting.

These operations should not consume LLM tokens unless interpretation or reasoning is genuinely required.

### Layer C: Delegated Workers

Responsible for independent execution of bounded tasks.

Existing agent workers:
- AgY.
- Vibe.
- GitHub Copilot.

Candidate model workers:
- DeepSeek Flash Free.
- Hy4 Flash Free.
- MiMo-V2.6-Flash Free.
- Nemotron 3.5 Super VL.
- Additional models discovered through OmniRoute.

Responsibilities:
- Documentation drafts.
- Independent code review.
- Test generation.
- Simple bug investigation.
- Small implementation tasks.
- Error-log analysis.
- Dependency research.
- Parallel analysis.

All model assignments should remain benchmark-driven.

---

## 3. Proposed Python Automation Features

Investigate the following opportunities.

### 3.1 Repository Reconnaissance

Create a deterministic repository inspection utility.

Potential functionality:
- Collect Git status and recent commits.
- Identify modified and untracked files.
- Map project structure.
- Detect programming languages and frameworks.
- Identify test suites and build commands.
- Inspect dependency manifests.
- Identify relevant configuration files.
- Generate a structured repository context report.

The output should be concise and consumable by Claude and other workers.

### 3.2 Automated Verification

Expand Handoff's existing verification capabilities.

Potential checks:
- Run relevant tests.
- Run formatters and linters.
- Perform syntax and import checks.
- Detect unintended file modifications.
- Detect changes outside assigned task scope.
- Validate expected output artifacts.
- Compare results against acceptance criteria.

Return structured results rather than large raw terminal outputs.

Failed checks should produce actionable reports that Claude can use to correct the implementation.

### 3.3 Intelligent Test Selection

Investigate dependency-aware test selection.

For example:
- Changes to worker adapters trigger relevant adapter tests.
- Changes to CLI arguments trigger CLI tests.
- Changes to shared orchestration trigger integration tests.
- Changes to configuration trigger configuration validation.

A full test suite must remain available for final verification.

Test selection must not silently omit important tests due to incomplete dependency information.

### 3.4 Worker Lifecycle Automation

Expand existing worker management to automate:
- Process launching.
- Completion monitoring.
- Timeout handling.
- stdout/stderr collection.
- Structured result parsing.
- Git diff collection.
- Usage and execution-time recording.
- Failure classification.

Claude should not need to manually manage these operations.

### 3.5 Context and Session Management

Investigate maintaining structured project and session state.

Potential information:
- Previous worker assignments.
- Completed tasks.
- Failed attempts.
- Relevant test results.
- Current Git state.
- Outstanding tasks.
- Architecture decisions.
- Relevant implementation history.

Allow Claude to request a compact context snapshot rather than repeatedly exploring the same repository.

Avoid duplicating information already maintained by Claude Code or existing Handoff components.

### 3.6 Automated Reporting

Generate concise structured reports containing:
- Work completed.
- Files modified.
- Tests executed.
- Tests passed or failed.
- Outstanding issues.
- Worker execution times.
- Token usage and cost where available.

Reports should be consumable by both humans and AI agents.

---

## 4. Cheap and Free Worker Delegation

Investigate delegating the following tasks.

| Task | Candidate worker | Verification |
|---|---|---|
| Initial code review | DeepSeek Flash | Independent verification |
| Unit test generation | DeepSeek Flash / MiMo | Execute generated tests |
| Documentation drafts | Hy4 / MiMo | Validate against actual code |
| Error-log analysis | Hy4 / MiMo | Reproduce the error |
| Simple bug investigation | MiMo | Reproduce and test |
| Dependency analysis | MiMo | Verify package metadata |
| Changelog generation | Python + cheap model | Compare with Git history |
| Security pattern scanning | Python + specialized models | Deterministic security checks |
| Duplicate code detection | Python | Review findings |
| Independent implementation | Hy4 / DeepSeek Flash | Tests and diff review |

These are proposed assignments, not fixed capabilities.

Models must earn their roles through Handoff's benchmark suite.

### 4.1 Independent Code Review Pipeline

Investigate implementing an automated multi-worker review workflow.

Proposed process:

1. Claude completes an implementation.
2. Handoff collects the relevant Git diff.
3. Multiple inexpensive workers independently review it.
4. Handoff aggregates and deduplicates findings.
5. Findings are classified by severity and confidence.
6. Where possible, deterministic checks or reproduction attempts validate findings.
7. Claude receives a concise review report.
8. Claude decides which findings require action.

Important constraints:
- Reviewers should not automatically modify the code they are reviewing.
- Avoid presenting unverified model opinions as confirmed bugs.
- Track false positives.
- Measure whether independent reviews actually discover issues Claude missed.

---

## 5. Claude Code Lifecycle Integration

Investigate using Claude Code lifecycle hooks to connect Handoff automation to existing workflows.

Potential integration points:

| Hook | Potential Handoff functionality |
|---|---|
| SessionStart | Generate repository context |
| PreToolUse | Inspect or block risky operations |
| PostToolUse | Run appropriate automated checks |
| Stop | Trigger completion verification |
| PostCompact | Restore relevant structured context |

The objective is to make Handoff automation available without requiring Claude to manually remember to invoke every utility.

Investigate hook execution overhead, recursion prevention and compatibility with existing Handoff workflows.

Do not introduce hooks that create unnecessary interruptions or duplicate existing checks.

---

## 6. Quality Preservation

Quality must be treated as a first-class requirement.

Offloading work is only beneficial if the resulting system maintains or improves output quality.

Every delegated task should have:
- Clearly defined inputs.
- A bounded scope.
- Explicit expected outputs.
- Appropriate verification.
- A defined failure and escalation path.

For critical work, Claude should retain final decision authority.

Low-cost model outputs should not be accepted solely because they appear plausible.

---

## 7. New Benchmark Metrics

Expand Handoff's benchmark suite to evaluate automation efficiency, not just worker coding ability.

Proposed metrics:

| Metric | Purpose |
|---|---|
| Claude token savings | Measure reduced primary-model consumption |
| Task completion rate | Ensure automation doesn't reduce success |
| First-attempt success | Measure initial correctness |
| Verification pass rate | Measure implementation reliability |
| Regression rate | Detect quality degradation |
| False-positive rate | Evaluate automated reviews |
| Execution time | Measure workflow speed |
| Worker cost | Measure economic efficiency |
| Human intervention | Measure additional supervision required |

### Primary success metric

**Claude token savings per successfully completed task, without a reduction in task quality.**

Compare equivalent tasks with automation enabled and disabled.

Account for additional worker tokens and execution costs so that apparent Claude savings do not conceal higher overall costs.

---

## 8. Proposed Development Priorities

These are suggested investigation priorities, not an implementation mandate.

| Priority | Feature | Approach |
|---|---|---|
| 1 | Repository context generator | Python |
| 2 | Automated verification expansion | Python |
| 3 | Test selection | Python |
| 4 | Worker result normalization | Python |
| 5 | Independent code review | Cheap workers |
| 6 | Session/context management | Python |
| 7 | Claude lifecycle integration | Hooks + Python |
| 8 | Automated task classification | Model + Python |

Prefer incremental additions that reuse existing Handoff infrastructure.

---

## 9. Architectural Constraints

Any proposed implementation should:

1. Preserve Handoff's existing orchestration architecture.
2. Preserve the existing Claude plugin workflow.
3. Preserve AgY, Vibe and Copilot as independent agent workers.
4. Keep agent workers separate from individual model workers.
5. Keep OmniRoute responsible for provider/model access rather than Handoff's overall orchestration.
6. Avoid unnecessary Python dependencies.
7. Keep deterministic automation independent of LLM availability.
8. Maintain existing Git isolation and validation safeguards.
9. Avoid duplicate functionality.
10. Make new automation optional and configurable.

---

## 10. Questions for Architectural Discussion

Before implementation, inspect the current codebase and answer:

1. Which of these capabilities does Handoff already implement?
2. Which existing components can be extended instead of replaced?
3. Which operations is Claude Code currently performing that Python could reliably handle?
4. Which operations would benefit from cheap model delegation?
5. How should automation be triggered: automatically, through Claude hooks, or explicitly through Handoff commands?
6. How should Handoff prevent recursive hook execution and duplicate work?
7. How should automation interact with worker isolation and Git worktrees?
8. What is the minimum viable implementation that produces measurable token savings?
9. How should benchmark comparisons account for additional worker costs?
10. Which features introduce unnecessary complexity and should be deferred?

## Expected Outcome

A more efficient Handoff architecture in which Claude Code focuses on high-value reasoning and implementation while Python handles routine execution and inexpensive workers handle bounded independent tasks.

The objective is not to minimize Claude usage at all costs.

It is to maximize the amount of high-quality engineering work completed per unit of primary-model tokens, time and total compute cost.
