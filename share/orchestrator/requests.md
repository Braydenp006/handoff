# Planning requests for comparing orchestrators

Each is a request this repo's maintainer really gave, with the commit it started
from. Give the same text, from that commit, to each orchestrator (Claude Code,
agy, later codex). Compare: first-try pass rate of the briefs it writes, steps and
tokens of the runs it spawns, merges that needed a fix (`handoff mark`), and its
own usage. The commit after the base is the reference result, not the answer key:
a different but correct design is fine.

| # | Request | Base | Reference |
| --- | --- | --- | --- |
| 1 | "Every merge is the same steps: apply the worktree diff, copy untracked test files, run the new tests plus the ones covering the touched files, mark it. Make that one command that prints one line, and add a way to wait for runs to end, and a digest of where the repo stands for the session hook." | `39132b1` | `c91819a` |
| 2 | "Turn the benchmark results into routing: a `handoff recommend` that prints, per category, the measured best worker:model and the command that would route it. It must never write the config itself." | `c0926be` | `8c24fbd` |
| 3 | "When a test fails I want one cheap worker to read the log and report the likely cause and smallest fix, condensed, so Claude does not read the log. The worker edits nothing." | `47d1945` | `47a600b` |
| 4 | "The Models tab should show when a model's latest week is clearly worse than its earlier weeks." | `47a600b` | `39807a2` |

Request 4 is small and well specified (one function, one test). Request 1 is wide
and has open design choices: it is the one that shows whether an orchestrator
plans or only splits.
