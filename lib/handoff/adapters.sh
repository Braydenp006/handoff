#!/usr/bin/env bash
# adapters.sh — the defaults an adapter file may override
#
# Sourced by bin/handoff; defines functions only, runs nothing.
# Defaults an adapter may override. cap detection and flag validation
# are optional: a worker with nothing to add inherits these.
adapter_cap() { return 1; }
adapter_validate() { return 0; }
