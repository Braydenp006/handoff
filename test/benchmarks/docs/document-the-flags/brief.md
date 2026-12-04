# Task: document every flag of tool.sh in the README

Category: docs

Scope: README.md

Read only: README.md, tool.sh

Do not touch: tool.sh, anything else.

`README.md` has a `## Usage` section that does not mention a single option,
while `tool.sh` accepts five. Run `bash tool.sh --help` to see the usage text
and the one-line description of each flag.

Document all of them in the `## Usage` section, with the same names the script
prints and no option the script does not accept. Leave the rest of the README,
including the `## License` section, as it is.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
