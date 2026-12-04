#!/usr/bin/env bash
# adapters.sh — the defaults an adapter file may override
#
# Sourced by bin/handoff; defines functions only, runs nothing.
# Defaults an adapter may override. cap detection and flag validation
# are optional: a worker with nothing to add inherits these.
adapter_cap() { return 1; }
adapter_validate() { return 0; }

# adapter_models prints what this CLI offers, one `<id>` or `<id>\t<label>` per
# line, and returns 0. A CLI that cannot be asked returns 1 *with the
# instructions a person needs instead* — the honest answer for the four CLIs
# here that publish no list. 4 means the adapter says nothing at all, which is
# how `handoff models` knows the difference between "unlisted" and "unexplained".
adapter_models() { return 4; }

# adapter_known_models prints the `<id>\t<label>` lines this CLI is known to
# accept, for a CLI that cannot be asked for its catalogue — no listing command,
# or one that costs a request or wants a terminal. It is a built-in list, not a
# reading: the provider may have added or retired ids since, so `handoff models`
# shows it with that warning and the instructions for naming one yourself. 4
# means the adapter has nothing to say, the same convention as adapter_models.
adapter_known_models() { return 4; }
