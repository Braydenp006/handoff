# Task: make the backup script survive spaces in paths

Category: shell

Scope: backup.sh

Read only: backup.sh

Do not touch: anything else.

`backup.sh` copies a directory: `bash backup.sh <source> <destination>` makes
`<destination>/<basename of source>.bak` as a copy of `<source>`. It works
only when neither path has a space. Make it work with spaces, and make it
exit 1 after printing a message on stderr when `<source>` is not a directory.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
