# Handoff — GitHub Actions & Agentic Workflows

**Status:** Proposed  
**Scope:** Repository automation and autonomous maintenance  
**Priority:** High  
**Dependencies:** GitHub Actions, GitHub CLI (`gh`), optional GitHub Agentic Workflows (`gh-aw`)

---

## 1. Objective

Introduce GitHub-native automation into Handoff to improve development reliability, reduce manual maintenance and enable autonomous repository management.

The implementation has two distinct layers:

1. **Deterministic automation:** GitHub Actions handles testing, linting, validation, releases and scheduled maintenance.
2. **Agentic automation:** GitHub Agentic Workflows enables controlled AI-driven investigation and repository maintenance.

These layers must remain independent of Handoff's core orchestration engine.

GitHub Actions should improve the reliability of Handoff itself, not become a competing orchestration system.

### Design principles

- No mandatory cloud dependencies for local Handoff usage.
- No dependency on Copilot AI credits for ordinary CI.
- Deterministic tasks should use ordinary scripts and GitHub Actions.
- AI workflows should only be introduced where they provide meaningful value.
- All automated changes must be auditable.
- Agentic workflows must operate with restricted permissions.
- CI must not require access to personal worker credentials.
- Local development and CI should share the same validation commands.

---

## 2. Architecture

### Automation architecture

```text
                 GitHub Repository
                        |
              GitHub Actions Platform
                        |
          +-------------+-------------+
          |             |             |
         CI          Releases      Scheduled
          |             |          Maintenance
          |             |             |
          +-------------+-------------+
                        |
                 Validation Scripts
                        |
                  Handoff CLI
                        |
          +-------------+-------------+
          |             |             |
        Tests        Linting       Validation
          |
          v
                 GitHub Agentic
                   Workflows
                        |
          +-------------+-------------+
          |             |             |
       Issue Triage  CI Analysis  Benchmark
                                   Analysis
                        |
                 Safe Outputs
                        |
                Issues / PRs
```

The existing Handoff CLI remains the authoritative execution interface.

GitHub Actions invokes existing scripts and commands wherever possible rather than duplicating business logic.

---

## 3. Phase A — Deterministic GitHub Actions

This is the first implementation priority.

### 3.1 Continuous Integration

Create `.github/workflows/ci.yml`.

Trigger on:
- Pull requests.
- Pushes to the primary branch.
- Manual workflow dispatch.

Responsibilities:

**Shell validation**
- ShellCheck on Bash scripts.
- Bash syntax validation.
- Validation of worker adapter scripts.
- Installation script checks.

**Python validation**
- Python syntax compilation.
- Import checks.
- Ruff linting where appropriate.
- TUI validation.

**Test suite**
- Run the existing unit and integration tests.
- Validate configuration parsing.
- Validate CLI command behaviour.
- Test JSON output contracts.
- Test worker adapter argument construction.
- Test error handling and exit codes.

**Installation validation**
- Test a clean installation.
- Verify executable permissions.
- Verify optional Python TUI detection.
- Verify operation without Python when the TUI is not requested.

CI should initially use the project's supported Linux environment. Add macOS testing if macOS is an officially supported platform.

### 3.2 Adapter Contract Tests

Create a dedicated adapter validation workflow or integrate it into CI.

Every worker adapter should be checked against a shared contract.

Tests should cover:

- Adapter discovery.
- Required function availability.
- Argument generation.
- Configuration validation.
- Output parsing.
- Error classification.
- Optional capability detection.
- Missing executable handling.

Use mocked worker executables for ordinary CI.

Real provider integrations should be tested separately because they require authentication, consume resources and can be unreliable.

### 3.3 Pull Request Validation

Every pull request should receive a clear validation summary.

Recommended checks:

| Check | Required |
|---|---|
| Bash syntax | Yes |
| ShellCheck | Yes |
| Python syntax | Yes |
| Python linting | Yes |
| Unit tests | Yes |
| Adapter contract tests | Yes |
| Installation smoke test | Yes |
| Real worker execution | No |

Require the deterministic checks to pass before merging.

---

## 4. Phase B — Release Automation

Create `.github/workflows/release.yml`.

Trigger on version tags such as `v1.0.0`.

Responsibilities:

1. Validate the tagged version.
2. Run the full test suite.
3. Build release artifacts.
4. Generate release notes.
5. Publish GitHub release.
6. Attach appropriate distribution artifacts.

Potential release artifacts:

- Source archive.
- Installation script.
- Versioned release bundle.
- Checksums.

The release process must not automatically publish a release if validation fails.

Use GitHub's official release mechanisms rather than introducing a separate hosting platform.

---

## 5. Phase C — Scheduled Maintenance

Create `.github/workflows/maintenance.yml`.

Use scheduled execution and manual dispatch.

Suggested tasks:

**Nightly**
- Run deterministic tests.
- Check installation scripts.
- Check for broken documentation links where practical.
- Detect dependency or tooling regressions.

**Weekly**
- Review dependency updates.
- Check supported CLI compatibility.
- Generate a repository health report.

**Monthly**
- Review deprecated worker flags and capabilities.
- Review adapter compatibility.
- Summarize unresolved maintenance issues.

Scheduled workflows should initially be read-only.

They should report problems rather than automatically changing the repository.

---

## 6. Phase D — GitHub Agentic Workflows

Introduce GitHub Agentic Workflows (`gh-aw`) only after deterministic CI is established.

The goal is to automate tasks that require reasoning rather than simple command execution.

These workflows are complementary to Handoff, not replacements for it.

### 6.1 Issue Triage Agent

Trigger:
- New GitHub issue.

Responsibilities:
- Categorize bug reports and feature requests.
- Identify likely affected components.
- Detect duplicate or related issues.
- Identify missing reproduction information.
- Suggest appropriate labels.

Output:
- Suggested labels.
- Issue summary.
- Possible affected components.

The agent should not close issues or make arbitrary repository changes.

### 6.2 CI Failure Investigation

Trigger:
- Failed CI workflow.

Responsibilities:
- Read the failing job logs.
- Identify the failing test or command.
- Inspect relevant source files.
- Determine whether the failure is likely related to a recent change.
- Suggest a potential fix.

Output:
- Failure explanation.
- Relevant files.
- Suggested remediation.
- GitHub issue or PR comment.

Initially, this agent should only report findings.

Automatic code modification should be considered only after the workflow proves reliable.

### 6.3 Benchmark Analysis

Trigger:
- New benchmark report or scheduled execution.

Responsibilities:
- Analyze benchmark trends.
- Identify regressions.
- Compare worker performance.
- Identify changes in execution cost and time.
- Detect unusual acceptance-rate changes.

Output:
- Benchmark summary.
- Notable regressions.
- Worker performance observations.
- Suggested follow-up investigations.

Important: the agent must never invent benchmark measurements or treat insufficient sample sizes as conclusive.

It should analyze existing benchmark records rather than independently run expensive model evaluations.

### 6.4 Documentation Maintenance

Trigger:
- Scheduled execution or relevant repository changes.

Responsibilities:
- Identify outdated documentation.
- Detect discrepancies between documented commands and CLI functionality.
- Identify missing worker documentation.
- Suggest README improvements.

Initially, generate suggestions or draft PRs rather than committing directly to the primary branch.

---

## 7. Security and Permissions

Security is particularly important because agentic workflows can access repository content and potentially propose changes.

### GitHub Actions

Use:
- Minimal `GITHUB_TOKEN` permissions.
- Explicit job-level permissions.
- Pinned third-party actions.
- Secret storage through GitHub Actions Secrets.
- No personal API keys in committed configuration.

### Agentic Workflows

Use:
- Read-only permissions by default.
- Sandboxed execution.
- Explicitly defined safe outputs.
- Restricted write access.
- Human review for code changes.
- No unrestricted access to repository secrets.

AI workflows should not be able to modify workflow definitions, security settings or protected branches without explicit approval.

Never expose Handoff users' local worker credentials to GitHub Actions.

---

## 8. Cost Management

The automation infrastructure should be inexpensive and predictable.

Prioritize deterministic workflows because they do not consume AI credits.

For agentic workflows:

- Set explicit per-run AI credit limits.
- Use small budgets for issue triage and reporting.
- Avoid running agents on every push.
- Prefer scheduled batching.
- Prevent repeated execution loops.
- Monitor actual GitHub Actions usage separately from AI consumption.

Do not assume GitHub Student benefits provide unlimited compute or AI usage. Verify current account entitlements and repository billing limits.

---

## 9. Proposed Repository Structure

```text
.github/
├── workflows/
│   ├── ci.yml
│   ├── release.yml
│   ├── maintenance.yml
│   ├── integration-tests.yml
│   └── benchmark-report.yml
│
├── agents/
│   ├── issue-triage.md
│   ├── ci-investigator.md
│   ├── benchmark-analyst.md
│   └── documentation-maintainer.md
│
└── instructions/
    └── repository-guidelines.md

tests/
├── unit/
├── integration/
└── adapters/

scripts/
├── ci/
│   ├── validate-shell.sh
│   ├── validate-python.sh
│   ├── validate-adapters.sh
│   └── smoke-install.sh
```

The `agents/` and `instructions/` locations are conceptual until aligned with the actual `gh-aw` configuration format and generated workflow structure.

Do not duplicate existing test scripts simply to fit this layout.

---

## 10. Implementation Roadmap

### Milestone 1 — CI Foundation

- [ ] Create CI workflow.
- [ ] Integrate ShellCheck.
- [ ] Integrate Python syntax and lint checks.
- [ ] Run existing tests.
- [ ] Add adapter contract tests.
- [ ] Add installation smoke test.
- [ ] Configure branch protection.

**Acceptance:** Every pull request receives reliable automated validation.

### Milestone 2 — Release Automation

- [ ] Create release workflow.
- [ ] Add version validation.
- [ ] Generate release artifacts.
- [ ] Publish tagged releases.
- [ ] Generate checksums.

**Acceptance:** A valid version tag can produce a complete, verified release.

### Milestone 3 — Scheduled Maintenance

- [ ] Add nightly CI.
- [ ] Add weekly dependency checks.
- [ ] Add compatibility reporting.
- [ ] Add repository health summaries.

**Acceptance:** Handoff can monitor its own deterministic health without manual intervention.

### Milestone 4 — Agentic Workflows

- [ ] Install and configure `gh-aw`.
- [ ] Implement issue triage.
- [ ] Implement CI failure investigation.
- [ ] Implement benchmark analysis.
- [ ] Add strict permissions and AI budgets.
- [ ] Evaluate agent output quality.

**Acceptance:** Agents can produce useful, auditable maintenance reports without unrestricted repository access.

---

## 11. Explicitly Out of Scope

This implementation should not introduce:

- A remote Handoff orchestration server.
- A second worker lifecycle implementation.
- Mandatory Copilot SDK integration.
- MongoDB or other external databases.
- A replacement for the existing benchmark engine.
- Automatic merging of agent-generated code.
- A cloud-hosted TUI.
- Mandatory Docker dependencies for local Handoff.

These can be revisited independently if a real requirement emerges.

---

## 12. Definition of Success

The implementation is successful when:

1. Every PR receives deterministic automated validation.
2. Worker adapters are tested against a consistent contract.
3. Releases can be generated reproducibly.
4. Scheduled maintenance detects repository regressions.
5. Agentic workflows can investigate issues and CI failures safely.
6. All automated changes remain reviewable.
7. Local Handoff functionality remains independent of GitHub Actions and `gh-aw`.

**Final architectural principle:**

GitHub Actions should make Handoff more reliable. GitHub Agentic Workflows should make maintaining Handoff less manual. Neither should replace Handoff itself.
