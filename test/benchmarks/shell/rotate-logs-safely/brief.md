# Task: make the log rotator safe to run on any log file name, and safe to run twice

Category: shell

Scope: rotate-logs.sh, lib/rotate.sh

Read only: rotate-logs.sh, lib/rotate.sh, config/rotate.conf, README.md,
test/smoke.sh

Do not touch: config/rotate.conf, README.md, test/smoke.sh.

This project rotates the program's logs on a cron. `rotate-logs.sh` reads
`config/rotate.conf` (`LOG_DIR`, `ARCHIVE_DIR`, `KEEP`), gzip-compresses each
log into `ARCHIVE_DIR/<name>.1.gz`, shifts the older rotations up a number, and
leaves the log in place and empty so the program keeps writing to the same file.

The rotator is run unattended on a machine where the log files are named by
other people, and the cron entry can overlap with the previous run or fire twice
after a restart. Make it hold up:

- every regular file in `LOG_DIR` whose name ends in `.log` is rotated, whatever
  its name contains: spaces, newlines, a leading `-`, shell metacharacters;
- anything in `LOG_DIR` that is not a log is left alone and never archived;
- `ARCHIVE_DIR/<name>.1.gz` holds, gzipped, exactly the content the log had
  before the run, and `KEEP` is respected: rotations shift up one number, the
  newest is `.1.gz`, and nothing numbered above `KEEP` is left behind;
- after the run the log file itself still exists, in place, and is empty;
- a second run with no new log output changes nothing in `ARCHIVE_DIR` at all —
  not a single file, not a name — and exits 0;
- the whole run holds an exclusive `flock` on a file `rotate.lock` in the
  project root. If that lock is already held, print a message to standard error,
  exit with status 3, and leave both `LOG_DIR` and `ARCHIVE_DIR` untouched;
- a successful run exits 0; any failure exits non-zero.

Only bash, gzip and coreutils may be used; no network. The script must keep
working when started from any directory.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
