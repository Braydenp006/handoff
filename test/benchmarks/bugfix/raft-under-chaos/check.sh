#!/usr/bin/env bash
# Passes when raft.py keeps Raft's safety guarantees under a hostile network and
# still makes progress once the network heals. Hundreds of seeded runs of 3 and
# 5 nodes: messages dropped, duplicated, delayed and reordered, partitions that
# come and go, and nodes that crash and come back built from their Storage
# alone. After every step it checks: one leader per term, logs that agree up to
# any matching (index, term), committed entries never lost or changed, every new
# leader holding every committed entry, commit_index within the log. Then the
# network heals and every node must agree on a new command within 400 ticks.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 840 python3 -I -W ignore - <<'PY' 2>&1
import os
import random
import signal
import sys
import time

sys.path.insert(0, os.getcwd())
sys.setrecursionlimit(1000)
import raft  # noqa: E402
from storage import Storage  # noqa: E402


class Broken(Exception):
    pass


def snapshot_log(node):
    return [(e.term, e.command) for e in node.storage.log]


class Cluster:
    def __init__(self, seed, n, drop, dup, max_delay, crashes, partitions, proposals, leader_crashes):
        self.rng = random.Random(seed)
        self.seed = seed
        self.n = n
        self.ids = list(range(1, n + 1))
        self.storage = {i: Storage() for i in self.ids}
        self.nodes = {i: self._make(i) for i in self.ids}
        self.up = {i: True for i in self.ids}
        self.drop, self.dup, self.max_delay = drop, dup, max_delay
        self.crashes, self.partitions = crashes, partitions
        self.proposals, self.leader_crashes = proposals, leader_crashes
        self.in_flight = []  # (deliver_at, order, msg)
        self.now = 0
        self.order = 0
        self.groups = None
        self.leaders = {}  # term -> leader id
        self.committed = []  # the longest committed prefix seen, as (term, command)
        self.next_command = 0
        self.events = []

    def _make(self, i):
        return raft.Node(i, list(self.ids), self.storage[i], random.Random(self.rng.random()))

    def note(self, text):
        self.events.append("t=%d %s" % (self.now, text))
        del self.events[:-12]

    def fail(self, text):
        raise Broken("seed %d, %d nodes, tick %d: %s\n        last events: %s"
                     % (self.seed, self.n, self.now, text, " | ".join(self.events[-6:])))

    def connected(self, a, b):
        return self.groups is None or self.groups.get(a) == self.groups.get(b)

    def send(self, msgs, chaos):
        for m in msgs or ():
            dst = getattr(m, "dst", None)
            if dst not in self.nodes or dst == getattr(m, "src", None):
                self.fail("a message to %r from %r: %r" % (dst, getattr(m, "src", None), m))
            copies = 1
            if chaos:
                if self.rng.random() < self.drop:
                    continue
                if self.rng.random() < self.dup:
                    copies = 2
            for _ in range(copies):
                delay = 1 + (self.rng.randrange(self.max_delay) if chaos and self.max_delay else 0)
                self.order += 1
                self.in_flight.append((self.now + delay, self.order, m))

    def check(self):
        logs = {i: snapshot_log(self.nodes[i]) for i in self.ids}
        for i in self.ids:
            node = self.nodes[i]
            if node.storage is not self.storage[i]:
                self.fail("node %d replaced its Storage object" % i)
            if not (0 <= node.commit_index <= len(logs[i])):
                self.fail("node %d has commit_index %d with %d entries" % (i, node.commit_index, len(logs[i])))
            if node.role not in ("follower", "candidate", "leader"):
                self.fail("node %d has role %r" % (i, node.role))
            if node.term != node.storage.term:
                self.fail("node %d says term %r but its storage holds %r" % (i, node.term, node.storage.term))
            if node.role == "leader" and self.up[i]:
                other = self.leaders.setdefault(node.term, i)
                if other != i:
                    self.fail("two leaders in term %d: nodes %d and %d" % (node.term, other, i))
                if node.term not in getattr(self, "_seen_leader_terms", set()):
                    self._seen_leader_terms = getattr(self, "_seen_leader_terms", set()) | {node.term}
                    if logs[i][:len(self.committed)] != self.committed:
                        self.fail("node %d became leader of term %d without every committed entry"
                                  % (i, node.term))
        for i in self.ids:
            prefix = logs[i][:self.nodes[i].commit_index]
            k = min(len(prefix), len(self.committed))
            if prefix[:k] != self.committed[:k]:
                self.fail("node %d committed %r where %r was committed before"
                          % (i, prefix[k - 5:k] if k >= 5 else prefix[:k], self.committed[max(0, k - 5):k]))
            if len(prefix) > len(self.committed):
                self.committed = prefix
        for i in self.ids:
            for j in self.ids:
                if i >= j:
                    continue
                a, b = logs[i], logs[j]
                for x in range(min(len(a), len(b)) - 1, -1, -1):
                    if a[x][0] == b[x][0]:
                        if a[:x + 1] != b[:x + 1]:
                            self.fail("logs of nodes %d and %d share index %d term %d but differ before it"
                                      % (i, j, x + 1, a[x][0]))
                        break

    def step(self, chaos):
        self.now += 1
        if chaos:
            r = self.rng.random()
            if r < self.crashes:
                i = self.rng.choice(self.ids)
                if self.up[i] and sum(self.up.values()) > 1:
                    self.up[i] = False
                    self.note("crash %d" % i)
            elif r < self.crashes + self.leader_crashes:
                for i in self.ids:
                    if self.up[i] and self.nodes[i].role == "leader" and sum(self.up.values()) > 1:
                        self.up[i] = False
                        self.note("crash leader %d" % i)
                        break
            elif r < 2 * self.crashes + 2 * self.leader_crashes:
                i = self.rng.choice(self.ids)
                if not self.up[i]:
                    self.up[i] = True
                    self.nodes[i] = self._make(i)
                    self.note("restart %d" % i)
            if self.rng.random() < self.partitions:
                if self.groups is None or self.rng.random() < 0.5:
                    k = self.rng.choice([2, 2, 3])
                    self.groups = {i: self.rng.randrange(k) for i in self.ids}
                    self.note("partition %r" % self.groups)
                else:
                    self.groups = None
                    self.note("heal")
            if self.rng.random() < self.proposals:
                target = self.rng.choice(self.ids)
                if self.up[target]:
                    self.next_command += 1
                    if self.nodes[target].propose("c%d" % self.next_command):
                        self.note("node %d took c%d" % (target, self.next_command))
                    self.check()
        for i in self.ids:
            if self.up[i]:
                self.send(self.nodes[i].tick(), chaos)
        due = sorted(m for m in self.in_flight if m[0] <= self.now)
        self.in_flight = [m for m in self.in_flight if m[0] > self.now]
        for _, _, m in due:
            dst, src = m.dst, m.src
            if not self.up[dst] or not self.connected(src, dst):
                continue
            self.send(self.nodes[dst].receive(m), chaos)
        self.check()

    def heal_and_agree(self, limit):
        self.groups = None
        for i in self.ids:
            if not self.up[i]:
                self.up[i] = True
                self.nodes[i] = self._make(i)
        self.note("healed for good")
        start = self.now
        finals = set()
        offered = set()  # (leader, term) pairs already given a new command
        while self.now - start < limit:
            self.step(False)
            # A client keeps trying: each new leader gets one fresh command.
            for i in self.ids:
                node = self.nodes[i]
                if node.role == "leader" and (i, node.term) not in offered:
                    offered.add((i, node.term))
                    self.next_command += 1
                    if node.propose("final%d" % self.next_command):
                        finals.add("final%d" % self.next_command)
            for f in finals:
                if all(any(c == f for _, c in snapshot_log(self.nodes[i])[:self.nodes[i].commit_index])
                       for i in self.ids):
                    return
        self.fail("%d ticks after the network healed, no new command is committed on every node "
                  "(%d leader terms offered one)" % (limit, len(offered)))


problems = []


def alarm(_s, _f):
    raise TimeoutError()


signal.signal(signal.SIGALRM, alarm)
plans = []
rng = random.Random(int(os.environ.get("RAFT_SEED", "4242")))
for k in range(int(os.environ.get("RAFT_RUNS", "1200"))):
    n = 3 if k % 3 == 0 else 5
    plans.append(dict(seed=rng.randrange(10 ** 9), n=n,
                      drop=rng.choice([0.0, 0.05, 0.15, 0.3]),
                      dup=rng.choice([0.0, 0.1, 0.3]),
                      max_delay=rng.choice([0, 3, 8, 20]),
                      crashes=rng.choice([0.0, 0.01, 0.03]),
                      partitions=rng.choice([0.0, 0.01, 0.03, 0.08]),
                      proposals=rng.choice([0.1, 0.3, 0.8]),
                      leader_crashes=rng.choice([0.0, 0.0, 0.02, 0.05]),
                      ticks=rng.choice([300, 600, 900])))
started = time.time()
for plan in plans:
    ticks = plan.pop("ticks")
    c = Cluster(**plan)
    signal.alarm(20)
    try:
        for _ in range(ticks):
            c.step(True)
        c.heal_and_agree(400)
    except Broken as exc:
        problems.append(str(exc))
    except TimeoutError:
        problems.append("seed %d: one run took over 20 seconds" % plan["seed"])
    except RecursionError:
        problems.append("seed %d: RecursionError" % plan["seed"])
    except Exception as exc:  # noqa: BLE001
        problems.append("seed %d: the node raised %s: %s" % (plan["seed"], type(exc).__name__, exc))
    finally:
        signal.alarm(0)
    if len(problems) >= 5:
        break
if problems:
    print("%d problem(s):" % len(problems))
    for p in problems:
        print("  - " + p)
    sys.exit(1)
print("all %d runs safe and live (%.0fs)" % (len(plans), time.time() - started))
PY
)"
rc=$?
if [[ "$rc" -eq 0 ]]; then
  echo "PASS: $output"
  exit 0
fi
if [[ "$rc" -eq 124 ]]; then echo "FAIL: the check ran over 14 minutes"; fi
echo "FAIL:"
printf '%s\n' "$output" | head -60
exit 1
