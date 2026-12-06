# Task: make the log rotator safe to run on any log file name, and safe to run twice

Category: shell

Scope: rotate-logs.sh, lib/rotate.sh

Read only: rotate-logs.sh, lib/rotate.sh, config/rotate.conf, README.md, test/smoke.sh

Where to look: how `rotate-logs.sh` drives `lib/rotate.sh` over `config/rotate.conf` (`LOG_DIR`, `ARCHIVE_DIR`, `KEEP`).

Do not touch: config/rotate.conf, README.md, test/smoke.sh.

It runs on a cron that can overlap with the previous run, on logs named by other people. This must hold:

- every regular file in `LOG_DIR` ending in `.log` is rotated, whatever its name contains: spaces, newlines, a leading `-`, shell metacharacters; anything else in `LOG_DIR` is left alone and never archived;
- `ARCHIVE_DIR/<name>.1.gz` holds, gzipped, exactly the content the log had before the run; `KEEP` is respected: rotations shift up one number, the newest is `.1.gz`, nothing numbered above `KEEP` is left behind;
- after the run the log still exists, in place, and is empty;
- a second run with no new log output changes nothing in `ARCHIVE_DIR` at all — not a single file, not a name — and exits 0;
- the whole run holds an exclusive `flock` on `rotate.lock` in the project root; if that lock is already held, print a message to standard error, exit 3, and leave `LOG_DIR` and `ARCHIVE_DIR` untouched;
- a successful run exits 0; any failure exits non-zero.

Only bash, gzip and coreutils; no network. It must work started from any directory.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
