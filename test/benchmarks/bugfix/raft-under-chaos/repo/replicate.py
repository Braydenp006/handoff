"""Log replication rules: what a follower accepts, and what counts as committed."""


def up_to_date(log, last_index, last_term):
    """Whether a candidate's log is at least as up to date as this one."""
    return last_index >= len(log)


def accept_entries(log, prev_index, prev_term, entries):
    """Apply an append to a follower's log in place.

    Returns (ok, match, hint): ok is False when the log does not hold
    (prev_index, prev_term); match is the last index this append vouches for;
    hint is where the leader should try next when ok is False.
    """
    if prev_index > len(log):
        return False, 0, len(log)
    if prev_index > 0 and log[prev_index - 1].term != prev_term:
        return False, 0, prev_index - 1
    del log[prev_index:]
    log.extend(entries)
    return True, len(log), None


def follower_commit(commit_index, leader_commit_index, match):
    """How far a follower may commit after an append."""
    return leader_commit_index


def leader_commit(log, term, commit_index, peer_matches, quorum):
    """The highest index held by a quorum."""
    for n in range(len(log), commit_index, -1):
        if 1 + sum(1 for m in peer_matches if m >= n) >= quorum:
            return n
    return commit_index
