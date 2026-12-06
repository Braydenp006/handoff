# Task: write docs/CONFIG.md, the one page that tells the truth about appctl's configuration

Category: docs

Scope: docs/CONFIG.md, README.md

Read only: bin/appctl, lib/options.sh, lib/defaults.sh, lib/env.sh, README.md, README.old

Where to look: the option parsing and defaults in `bin/appctl`, `lib/options.sh`, `lib/defaults.sh`, `lib/env.sh`.

Do not touch: bin/, lib/, anything outside Scope.

`appctl` takes its settings from four places at once and nothing says which values it ends up with: the README points at an old page, and that page disagrees with the program. Write `docs/CONFIG.md`, the configuration page a reader can trust:

- every option `appctl` accepts, with a one-line description, and no option it does not accept;
- one line per setting, naming the setting, the environment variable it is read from, and its real built-in default;
- the order the four sources win in, written out on a single line, highest first.

The program is the truth: `--help` lists the options and `--dry-run` prints the settings it resolved. Do not invent an option, a variable or a default, and do not edit the program to match the page.

`README.md` must send readers to `docs/CONFIG.md`, and must no longer mention `README.old`.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
