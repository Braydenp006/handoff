"""One Raft node. The network and the clock are outside: they call tick,
receive and propose, and deliver whatever messages those calls return."""

from messages import Append, AppendReply, Entry, RequestVote, Vote
from replicate import accept_entries, follower_commit, leader_commit, up_to_date

ELECTION_MIN = 10
ELECTION_MAX = 20  # exclusive
HEARTBEAT = 3


class Node:
    def __init__(self, node_id, peers, storage, rng):
        self.id = node_id
        self.peers = [p for p in peers if p != node_id]
        self.storage = storage
        self.rng = rng
        self.role = "follower"
        self.voted_for = None
        self.commit_index = 0
        self.votes = []
        self.next_index = {}
        self.match_index = {}
        self.since_heartbeat = 0
        self._reset_timer()

    @property
    def term(self):
        return self.storage.term

    def _reset_timer(self):
        self.elapsed = 0
        self.timeout = self.rng.randrange(ELECTION_MIN, ELECTION_MAX)

    def _quorum(self):
        return (len(self.peers) + 1) // 2 + 1

    def tick(self):
        if self.role == "leader":
            self.since_heartbeat += 1
            if self.since_heartbeat >= HEARTBEAT:
                self.since_heartbeat = 0
                return [self._append_for(p) for p in self.peers]
            return []
        self.elapsed += 1
        if self.elapsed < self.timeout:
            return []
        self.storage.term += 1
        self.voted_for = self.id
        self.role = "candidate"
        self.votes = [self.id]
        self._reset_timer()
        log = self.storage.log
        last_term = log[-1].term if log else 0
        return [RequestVote(self.id, p, self.term, len(log), last_term) for p in self.peers]

    def _append_for(self, p):
        log = self.storage.log
        prev = self.next_index[p] - 1
        prev_term = log[prev - 1].term if prev > 0 else 0
        return Append(self.id, p, self.term, prev, prev_term, tuple(log[prev:]), self.commit_index)

    def propose(self, command):
        if self.role != "leader":
            return False
        self.storage.log.append(Entry(self.term, command))
        return True

    def receive(self, msg):
        if isinstance(msg, (RequestVote, Append)) and msg.term > self.term:
            self.storage.term = msg.term
            self.voted_for = None
            self.role = "follower"
        if isinstance(msg, RequestVote):
            granted = (msg.term == self.term and self.voted_for in (None, msg.src)
                       and up_to_date(self.storage.log, msg.last_log_index, msg.last_log_term))
            if granted:
                self.voted_for = msg.src
                self._reset_timer()
            return [Vote(self.id, msg.src, self.term, granted)]
        if isinstance(msg, Vote):
            if self.role == "candidate" and msg.granted:
                self.votes.append(msg.src)
                if len(self.votes) >= self._quorum():
                    self.role = "leader"
                    n = len(self.storage.log) + 1
                    self.next_index = {p: n for p in self.peers}
                    self.match_index = {p: 0 for p in self.peers}
                    self.since_heartbeat = 0
                    return [self._append_for(p) for p in self.peers]
            return []
        if isinstance(msg, Append):
            if msg.term < self.term:
                return [AppendReply(self.id, msg.src, self.term, False, 0)]
            self.role = "follower"
            self._reset_timer()
            ok, match, hint = accept_entries(self.storage.log, msg.prev_index, msg.prev_term, msg.entries)
            if not ok:
                return [AppendReply(self.id, msg.src, self.term, False, 0, hint)]
            self.commit_index = follower_commit(self.commit_index, msg.commit, match)
            return [AppendReply(self.id, msg.src, self.term, True, match)]
        if isinstance(msg, AppendReply):
            if self.role != "leader":
                return []
            p = msg.src
            if msg.success:
                self.match_index[p] = msg.match_index
                self.next_index[p] = msg.match_index + 1
                self.commit_index = leader_commit(self.storage.log, self.term, self.commit_index,
                                                  list(self.match_index.values()), self._quorum())
                return []
            self.next_index[p] = max(1, self.next_index[p] - 1)
            return [self._append_for(p)]
        return []
