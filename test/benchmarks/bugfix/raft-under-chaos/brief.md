# Task: make our Raft node safe under a hostile network

Category: bugfix

Scope: raft.py, replicate.py

Read only: README.md, raft.py, replicate.py, messages.py, storage.py, tests/test_raft.py

Where to look: elections, votes and replies in raft.py; the follower's log, commit and up-to-date rules in replicate.py.

Do not touch: messages.py, storage.py, tests/, README.md.

The config store's replication layer passes its tests on a perfect network and
loses committed writes in staging, where packets drop, repeat and arrive late,
the network splits, and servers crash. README.md is the contract: the API, what
survives a crash, the network the node must survive, and five guarantees.
- Keep every guarantee in README under drops, duplicates, delays, reordering,
  partitions and crashes, for 3 and 5 servers.
- A restarted server is rebuilt from its Storage alone.
- Once the network heals, a new leader's commands commit everywhere.
- Keep `Node`'s constructor, `tick`, `receive`, `propose`, `role`, `term` and
  `commit_index` as they are, and the messages in messages.py.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
