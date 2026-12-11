"""The messages nodes send each other. Do not change: the network reads src and dst."""

from dataclasses import dataclass
from typing import Any, Optional, Tuple


@dataclass(frozen=True)
class Entry:
    term: int
    command: Any


@dataclass(frozen=True)
class RequestVote:
    src: int
    dst: int
    term: int
    last_log_index: int
    last_log_term: int


@dataclass(frozen=True)
class Vote:
    src: int
    dst: int
    term: int
    granted: bool


@dataclass(frozen=True)
class Append:
    src: int
    dst: int
    term: int
    prev_index: int
    prev_term: int
    entries: Tuple[Entry, ...]
    commit: int


@dataclass(frozen=True)
class AppendReply:
    src: int
    dst: int
    term: int
    success: bool
    match_index: int
    hint: Optional[int] = None
