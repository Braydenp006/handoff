#!/usr/bin/env python3
"""Fail when a relative markdown link points at a file that is not there.

Local links only: nothing here touches the network, so it cannot flake. Benchmark
fixtures and generated folders are skipped.
"""
import glob
import os
import re
import sys

SKIP = ("graphify-out", ".handoff", "test/benchmarks", "node_modules", ".git/")
bad = []
for path in sorted(glob.glob("**/*.md", recursive=True)):
    if path.startswith(SKIP):
        continue
    text = open(path, encoding="utf-8").read()
    for m in re.finditer(r"\]\(([^)#\s]+)(#[^)]*)?\)", text):
        target = m.group(1)
        if re.match(r"[a-z]+:", target):  # https:, mailto:
            continue
        if not os.path.exists(os.path.normpath(os.path.join(os.path.dirname(path), target))):
            bad.append(f"{path}: {target}")
print("\n".join(bad) if bad else "all local doc links resolve")
sys.exit(1 if bad else 0)
