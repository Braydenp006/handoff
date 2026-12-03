# Handoff — TUI and core architecture design

Provenance: recovered from `noteforme.txt` (gitignored) on 2026-12-03, so the
design survives in version control. The original text is unchanged below; the
status table is added by the implementation.

## Status in this repository

| Design section | State |
| --- | --- |
| §3 Shared core | `bin/handoff` is the core: orchestration, workers, git isolation, config, usage. The TUI and the plugin both go through it. |
| §7 `handoff status` | **built** — one JSON object: config, workers, git, worktrees, usage, diagnostics. |
| §3 Shared interfaces | **built** for usage (`handoff-report --json`) and diagnostics (`handoff doctor --json`). |
| §4 Overview | **built** — the landing screen holds system, workers and usage together (§4's own list), plus recent runs. |
| §4 Workers (management) | **built** — the list plus a detail panel per worker (command, PATH, adapter state, provider, model, resume, config, usage, recent runs). Actions go through `handoff config`: `d` default, `e` enable/disable, `m` model, `a` add, `x` remove. `handoff config` is the only writer of `.handoff.json`; `enabled: false` is enforced by a run. |
| §4 Usage & quotas / History / Settings | **built**: usage is merged into Overview (one screen, no tab of its own), History lists the last runs, Settings is read-only. Quotas are built as far as the sources go: Overview draws a bar, the percentage left, the reset countdown and the pace per worker from `handoff quota`, and a worker that publishes nothing says so instead of showing a figure. |
| §4 layout and theme | **built**: width-aware (whole columns drop rather than a number being cut), colour from the terminal's own palette on its default background, `NO_COLOR` and `HANDOFF_ASCII` honoured, `--dump` always plain. The one exception to the palette rule is the pace bands: five shades for one idea, drawn from the 256-colour cube when the terminal reports it (green-yellow, yellow, orange, red) and folded onto green/yellow/red when it does not. A quota row is coloured by its pace when the core could project one, because the percentage left alone says the wrong thing three quarters into a window. |
| §4 / §7 Run (the one action) | **built** — pick a brief, see the core's own `--dry-run` plan, confirm with `y`, then stream `handoff <brief>`. The UI adds no flag, so it cannot commit, prune or force; quitting mid-run does not kill the worker. `handoff-tui --plan BRIEF` prints that plan without a terminal. |
| §7 `handoff report` | **built** — delegates to `handoff-report`. |
| §6 Benchmark engine | **built** in the core: `handoff benchmark <brief> [--workers a,b] [--models x,y] [--repeat N]`, plus `list` and `show`. One ordinary run per combination (its own branch, worktree, guards, acceptance and usage row), a manifest and one stored run object per sample in `.handoff/benchmarks/<id>/`, and one aggregation — pass rate, median time, median tokens, cost (or `n/a`), each sample checked against its `usage.csv` row. |
| §4 Benchmarks view (priority 7) | **built** as tab 5: `handoff benchmark list --json` for the sweeps this repo has run, `handoff benchmark show --json` for the selected one, rendered as the same matrix the CLI prints (pass rate, median time, tokens, cost or `-`, and the `usage.csv` cross-check). `b` plans a sweep — brief → the core's `--dry-run` for every combination → `y` — and the TUI adds no flag of its own. |
| §4 Savings, measured half | **built** as the `saved` column in tab 5: claude's reported cost for the same brief minus this row's, only where both reported a cost and both passed. |
| §4 Price table | **built** as `handoff prices`: a model's USD per million tokens, typed once through `handoff config --user` and stamped with the day it was typed (no vendor page is fetched and no catalogue is shipped, because nothing here can verify one). A model a configured worker asks for but nobody priced is listed as `not priced`. `--tokens IN,OUT` prices a token count, in/out/cache separately. |
| §4 Currency | **built**: `currency.code` and `currency.per_usd` are typed and stamped like a price, and every figure `handoff prices` renders follows them — with a code but no rate the amounts stay in USD, with the `$` still on them, and the table says why. The wizard asks for both in step 5; `status` carries them. |
| §4 Savings, estimated half | **not built, specified**: what claude would have cost, estimated from a run's own token counts times a typed price, labelled `~` and never summed with a measured figure — plus the running tally in money and claude tokens. The spec is [`savingsnext.md`](savingsnext.md). |
| §4 Marketplace / recommendations | **not built** — the Planned view lists each one and its current manual workaround, so the gap is visible in the app; the definition of "better", the `Category:` line and the registry decision are in [`savingsnext.md`](savingsnext.md). |
| §5 Init wizard | **built** — `handoff init` asks the seven steps on a terminal, and so does the first run of `handoff` on a machine that has never been set up; `w` in Settings runs it again, and `handoff doctor` remains the check. Resumable and idempotent because every answer is written through `handoff config` the moment it is given: `q` keeps what is written and the next run asks only the rest, and an all-enter re-run leaves the config byte for byte the same. It never asks for a credential (each worker keeps its own login) and never spends quota (step 7 is `doctor`). The one optional install — `antigravity-usage`, the only quota source that needs a second CLI — is offered and run only after a `y`. No terminal keeps the old one-shot scaffold, so a pipe, a script and CI are untouched. |
| §8 Python + Textual | **deviated**: python3 stdlib `curses`. Textual would break §10's "a plugin-only user should not need Textual installed" and add a pip step; curses needs nothing beyond python3. |
| §9 Priorities 1–4 | done, plus the Run view, priority 6 (the benchmark engine), priority 7 (its comparison view) and priority 4 (the wizard). Of 8, the price table and the display currency are built; the estimate, the tally, recommendations and the marketplace are specified in [`savingsnext.md`](savingsnext.md) and are what comes next. |

## Original design document

Handoff Terminal Integration — Design Document
Version 1.0 · December 2026 · Proposed architecture
1. Overview
Handoff will evolve into a terminal-based management and orchestration environment built around Claude Code.

Rather than introducing OpenCode or another standalone coding-agent CLI, Handoff will provide its own Terminal User Interface (TUI) for managing workers, configuring orchestration, monitoring usage, and benchmarking performance.

Claude Code remains the primary conversational coding interface. Handoff provides the infrastructure and management layer around it.

The TUI, CLI, and Claude integration must all use the same underlying Handoff core.
2. Goals
- Provide a single terminal interface for managing Handoff.
- Make worker installation, authentication, configuration, and management accessible through the TUI.
- Display connected workers and allow users to discover and add new ones.
- Monitor usage, costs, quotas, task history, and potential savings.
- Integrate a benchmark suite to compare worker performance.
- Preserve existing CLI functionality for scripting and automation.
- Keep Claude Code as the primary coding interface.
Non-goal: Build another conversational coding agent or replace Claude Code with OpenCode.
3. Proposed architecture
User interfaces
Handoff TUI

Interactive management


Handoff CLI

Commands and automation



Claude Code integration

Primary conversational interface



Handoff Core
Orchestration


Worker management


Configuration


Git isolation


Usage tracking


Benchmark engine





Worker adapters
AgY
Copilot
Future workers

Common adapter interface; provider-specific execution


The benchmark engine uses the same worker adapters and execution infrastructure as normal Handoff tasks. This ensures benchmark results reflect actual usage rather than a separate implementation.
4. TUI design
The main command, handoff, opens the interactive terminal application.
Main navigation
Section	Responsibilities
Overview	System status, recent tasks, connected workers, key metrics
Workers	View, configure, enable, disable, and manage workers
Marketplace	Discover and add supported workers
Usage & quotas	Track Claude and worker usage, limits, and resets
Savings	Compare estimated costs against Claude-only execution
Benchmarks	Run tests and compare worker performance
History	Inspect previous tasks, outcomes, and execution details
Settings	Configure defaults, safety, and orchestration preferences

Overview screen
The landing screen should provide an immediate understanding of the system:
- Claude Code connection status.
- Active and available workers.
- Recent task executions.
- Success rate and average execution time.
- Estimated cost and savings.
- Worker quota warnings.
- Benchmark status and latest results.
Worker management
Each worker should have a dedicated detail view containing:
- Installation and authentication status.
- Provider and supported models.
- Default model selection.
- Usage and quota information, where available.
- Recent execution history.
- Benchmark performance.
- Enable/disable controls.
The initial installation should support AgY and GitHub Copilot. Additional workers should be discoverable through the marketplace without requiring changes to the TUI architecture.

Worker pricing and student benefits should be stored as verifiable, date-stamped catalogue information rather than assumed to be permanently accurate.
5. Initialization flow
handoff init launches an interactive setup wizard.
1. Welcome: Explain Handoff and the setup process.
2. System diagnostics: Check Git, required dependencies, and Claude Code.
3. Claude integration: Detect and configure the existing Claude Code integration.
4. AgY setup: Detect or install the CLI, authenticate, select a model, and test execution.
5. Copilot setup: Detect or install the CLI, verify GitHub authentication and entitlement, select a model, and test execution.
6. Worker preferences: Select default worker, fallback behavior, and execution limits.
7. Safety configuration: Configure Git isolation, allowed write scope, forbidden paths, and acceptance tests.
8. Verification: Run diagnostics and display the final configuration.
The wizard should be resumable and idempotent. Re-running initialization must not unnecessarily reinstall workers, overwrite credentials, or duplicate configuration.

Credentials should remain in the worker's native authentication system or the operating system's credential store, never in Handoff's regular configuration file.
6. Benchmark suite
The benchmark suite is a core feature of Handoff, not an unrelated utility.

Its purpose is to answer:

Which worker should Handoff use for a particular type of coding task, considering cost, quality, and speed?
Benchmark capabilities
- Execute a standardized set of coding tasks against selected workers.
- Run identical tasks across different workers and models.
- Validate results using automated acceptance tests.
- Record execution time, retries, token usage, and estimated cost.
- Compare results across workers and models.
- Identify the best worker for different task categories.
Benchmark metrics
Metric	Purpose
Success rate	Did the worker satisfy the acceptance tests?
Execution time	How long did the task take?
Cost	What was the estimated execution cost?
Token usage	How many input/output tokens were consumed?
Retry count	How often did execution need to be repeated?
Quality	Did the result meet the task's additional quality criteria?

Benchmark results should distinguish between provider, model, and worker. Where actual cost or token information is unavailable, record it as unavailable rather than inventing an estimate.
Benchmark interface
The TUI should allow users to:
- Browse available benchmarks.
- Run a benchmark against selected workers.
- Compare historical benchmark runs.
- View detailed results for individual tasks.
- Identify the best-performing worker by task category.
Benchmark results can eventually inform Handoff's worker-selection recommendations.
7. CLI integration
The existing CLI should remain fully supported.

Proposed commands:
handoff              # Open the TUI
handoff init         # Launch setup wizard
handoff doctor       # Run system diagnostics
handoff run          # Execute a delegated task
handoff report       # Generate execution reports
handoff benchmark    # Run benchmark suite
handoff update       # Update Handoff
handoff uninstall    # Remove Handoff


The TUI must not implement its own orchestration or worker-management logic. It should invoke the same core functions used by the CLI.

This prevents behavior from diverging between interactive and automated usage.
8. Technical implementation
Recommended initial stack: Python + Textual.

Textual provides a practical foundation for a multi-screen terminal application with keyboard navigation, tables, status indicators, and interactive workflows.

 to the existing repository rather than moving working code unnecessarily.
9. Implementation priorities
Priority	Deliverable
1	Shared core interfaces for TUI and CLI
2	Basic TUI navigation and overview
3	Worker management for AgY and Copilot
4	Initialization wizard
5	Usage, quotas, and history screens
6	Benchmark engine and result storage
7	Benchmark comparison UI
8	Marketplace and worker recommendations

The benchmark engine should be designed alongside the core interfaces, even if its full UI arrives later.
10. Design principles
1. Claude remains the brain. Handoff manages execution and infrastructure rather than replacing Claude's conversational experience.
2. One source of truth. CLI, TUI, and Claude integration share the same configuration and core logic.
3. Modular workers. Adding a worker should require an adapter, not a redesign of the application.
4. Measurable performance. Worker recommendations should be grounded in benchmark and real execution data.
5. Transparent costs. Separate measured costs from estimates and unavailable data.
6. Safe execution. Preserve Git isolation, scope validation, and explicit execution limits. Do not treat agent instructions as a security sandbox.
7. Local-first. Handoff should remain usable as a local terminal application without requiring a hosted dashboard.

End goal: Handoff becomes a complete terminal control center for Claude Code and its delegated workers. Users talk to Claude as they normally would, while Handoff handles worker management, execution, monitoring, benchmarking, and optimization behind the scenes.

Different users will want different levels of involvement:
- Some people just want Claude to delegate work to cheaper models without changing their workflow.
- Others want a complete environment for managing workers, monitoring costs, benchmarking models, and configuring orchestration.
You can support both without maintaining two separate products.
Recommended product structure
Handoff
One orchestration engine, two interfaces

Claude Code Plugin
Lightweight
For users who want delegation directly inside Claude Code.
- Claude-driven delegation
- Automatic worker selection
- Task execution and validation
- Basic usage reporting


Handoff TUI
Full management
For users who want complete control over their setup.
- Everything in the plugin
- Worker installation and management
- Usage, quotas, and savings
- Benchmark suite
- Configuration and analytics



Shared Handoff Core

Orchestration · Workers · Git · Configuration · Usage · Benchmarks


How I would structure the product
I'd make Handoff a standalone local application with an optional Claude Code integration.
Component	Responsibility
Handoff Core	All orchestration and worker logic
Claude Code Plugin	Connect Claude to Handoff
Handoff CLI	Commands, automation, diagnostics
Handoff TUI	Full management interface
Benchmark Engine	Evaluate workers and models

The important distinction is that the Claude plugin becomes an interface to Handoff Core, not the place where all the actual functionality lives.
Installation experience
I'd offer two clear installation paths:

Option A — Claude Code integration
# Install the Handoff Claude Code plugin
# Configure the integration
# Start delegating tasks through Claude


Option B — Full Handoff
# Install Handoff
handoff init

# Launch the management interface
handoff


The full installation could also install and configure the Claude Code integration.
One architectural decision I'd make now
Make the TUI and plugin independently usable.

For example:
- A plugin-only user should not need Textual installed.
- A TUI user should not need to use the TUI to execute every task.
- Both should read the same configuration and usage records.
- Installing the TUI should not break an existing plugin installation.
- A user should be able to upgrade from plugin-only to the full application without rebuilding their configuration.
I'd also keep benchmark functionality in the core package, even if access to running and comparing benchmarks is primarily through the TUI.
My recommendation
Position Handoff as:

Handoff — Multi-model delegation for Claude Code, with an optional full terminal management environment.

This gives you two adoption paths:
1. Easy entry: Users install the plugin and immediately get value.
2. Power-user upgrade: Users install the full Handoff environment when they want more control and visibility.
I would update the design document to reflect this as a fundamental architectural requirement: Handoff is no longer exclusively a Claude Code plugin, but it remains fully usable as one.
