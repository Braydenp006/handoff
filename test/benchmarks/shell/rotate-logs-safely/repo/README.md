# log-rotation

A small cron-driven log rotator. The program appends to `logs/*.log`; this
directory keeps the rotations.

    bash rotate-logs.sh

`config/rotate.conf` sets the three knobs:

- `LOG_DIR` — where the program writes its logs;
- `ARCHIVE_DIR` — where rotations are kept;
- `KEEP` — how many rotations to keep per log.

Every log in `LOG_DIR` is gzip-compressed into `ARCHIVE_DIR/<name>.1.gz`, the
previous `<name>.1.gz` becomes `<name>.2.gz`, and so on down to `KEEP`. The log
itself is left in place and empty so the program keeps writing to the same file
descriptor.

Rotations are run from cron, so a run may overlap with the previous one, and the
same minute may run twice after a restart. Both are handled by the script, and
`test/smoke.sh` is a quick check after a change.
