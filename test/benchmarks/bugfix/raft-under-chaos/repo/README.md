# raft

The replication layer under our config store: each server runs one `raft.Node`,
and the store only reads entries the node reports as committed. This file is the
contract; the network and the clock live outside the node.

## API

- `Node(node_id, peers, storage, rng)`: `node_id` is an int, `peers` the ids of
  every server in the cluster (this one included), `storage` a
  `storage.Storage`, `rng` a `random.Random` to draw election timeouts from.
- `node.tick()`: one unit of time passed. Returns a list of messages to send.
- `node.receive(msg)`: a message arrived. Returns a list of messages to send.
- `node.propose(command)`: a client's command. A leader appends it to its log at
  the next index, in its current term, and returns True; any other node returns
  False and changes nothing.
- Readable at any time: `node.role` (`"follower"`, `"candidate"` or
  `"leader"`), `node.term` (equal to `storage.term`), `node.commit_index` (how
  many log entries, from the start, are committed: 0 to `len(storage.log)`) and
  `node.storage`.

Messages are the dataclasses in `messages.py`; every message a node returns has
`src` set to the node's id and `dst` to another server's id. Log indexes start
at 1: index i is `storage.log[i - 1]`, an `Entry(term, command)`.

## Persistence

`storage.term`, `storage.voted_for` and `storage.log` are everything a server
keeps across a crash. A crash happens only between calls, and a restarted
server is a new `Node` built from the same `Storage` object (and a new `rng`),
so whatever a call leaves there when it returns is what survives; anything kept
elsewhere is lost. Never replace the `Storage` object itself.

## The network and the clock

The network may drop, duplicate, delay and reorder any message, and may split
the cluster into groups that cannot reach each other for a while. Servers crash
and restart. Ticks are the only clock: a follower or candidate that hears
nothing that keeps it waiting starts an election after a timeout drawn from
`rng` between 10 and 19 ticks; a leader sends every other server something at
least every 3 ticks. Messages from the past (older terms, old replies, repeats)
keep arriving long after they were sent.

## Guarantees (checked after every call)

1. Election safety: at most one leader in any term.
2. Log matching: if two logs hold an entry with the same index and term, the
   logs are identical up to and including that index.
3. Committed entries are never lost or changed: once any server reports index
   i committed, every server that reports i committed, at any later time, holds
   the same entry there.
4. Leader completeness: a server that becomes leader already holds every entry
   committed before that moment.
5. Progress: once the network delivers every message within a tick and no
   server is down, a leader is elected and a command it accepts is committed on
   every server within a few hundred ticks, even if earlier leaders left
   uncommitted entries behind.

The algorithm is Raft (Ongaro and Ousterhout, "In Search of an Understandable
Consensus Algorithm", 2014): elections with randomized timeouts and up-to-date
logs, log replication with consistency checks, and commitment by majority.
