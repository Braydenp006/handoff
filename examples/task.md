# Task: restyle the conflict screen

Scope: src/screens/ConflictScreen.kt
Read only: src/screens/ConflictScreen.kt, design/tokens.json
Requires: ./gradlew
Do not touch: anything outside Scope. Do not commit, push or switch branches.
Acceptance: `./gradlew assembleDebug`
Report: files changed, tests run, uncertainties. Do not commit.

<!--
Every line above is load-bearing:

# Task:  one line. It becomes the branch slug (handoff/restyle-the-conflict-screen).
Scope:   the files or packages the worker may change. Required. A path listed in
         forbidden[] is refused here, before any quota is spent.
Read only: the files the worker may open. Keep it tight; every step re-sends the
         whole conversation, so a wide list is the main cost driver. 12 entries
         is the default warning limit.
Requires: commands the worker needs on PATH. Optional; checked before branching,
         so a missing tool fails in a second instead of after a ten-minute run.
Acceptance: one runnable command, in backticks. The harness runs it once, itself,
         after the last round. Keep it the cheapest check that proves the task.
Report:  remind the worker not to commit; the harness never does it for you.

Keep the brief under 30 lines (default warning), batch several screens into one
brief instead of several runs, and name every file rather than saying "the
screens directory".
-->
