"""What a node keeps across a crash. Do not change.

A restarted node is built again from the same Storage object and nothing else;
whatever a call to the node leaves here when it returns is what survives.
"""


class Storage:
    def __init__(self):
        self.term = 0
        self.voted_for = None
        self.log = []  # Entry objects; log index i (from 1) is self.log[i - 1]
