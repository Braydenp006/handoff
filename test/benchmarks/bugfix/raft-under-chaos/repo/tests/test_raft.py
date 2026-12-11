import random
import sys
import unittest

sys.path.insert(0, ".")

from raft import Node  # noqa: E402
from storage import Storage  # noqa: E402


def run(nodes, ticks, propose=()):
    """A perfect network: every message arrives on the next tick."""
    queue = []
    for t in range(ticks):
        for cmd_tick, cmd in propose:
            if cmd_tick == t:
                for n in nodes.values():
                    if n.propose(cmd):
                        break
        out = []
        for n in nodes.values():
            out += n.tick()
        for m in queue:
            out += nodes[m.dst].receive(m)
        queue = out


class RaftTest(unittest.TestCase):
    def cluster(self, size, seed=1):
        ids = list(range(1, size + 1))
        rng = random.Random(seed)
        return {i: Node(i, ids, Storage(), random.Random(rng.random())) for i in ids}

    def test_one_leader_is_elected(self):
        nodes = self.cluster(3)
        run(nodes, 60)
        self.assertEqual(sum(n.role == "leader" for n in nodes.values()), 1)

    def test_commands_commit_everywhere(self):
        nodes = self.cluster(5)
        run(nodes, 120, propose=[(60, "x"), (61, "y"), (70, "z")])
        for n in nodes.values():
            self.assertEqual([e.command for e in n.storage.log[:n.commit_index]], ["x", "y", "z"])

    def test_only_a_leader_takes_commands(self):
        nodes = self.cluster(3)
        self.assertFalse(nodes[1].propose("x"))


if __name__ == "__main__":
    unittest.main()
