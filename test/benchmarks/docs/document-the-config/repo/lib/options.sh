# Every option appctl accepts, one per line:
#
#   flag|setting|environment variable|value or flag|one-line description
#
# The environment variable column is empty for switches: a switch is true when
# it is typed on the command line and false otherwise.
APPCTL_OPTIONS='
--workers|workers|APPCTL_WORKERS|value|How many jobs run at once.
--queue|queue|APPCTL_QUEUE|value|Queue name to pull jobs from.
--timeout|timeout|APPCTL_TIMEOUT|value|Seconds a single job may run.
--retries|retries|APPCTL_RETRIES|value|Tries per job before it is dropped.
--log-level|log_level|APPCTL_LOG_LEVEL|value|One of debug, info, warn, error.
--config|config|APPCTL_CONFIG|value|Read settings from this file.
--dry-run|dry_run||flag|Print the resolved settings and stop.
--help|help||flag|Print this text and exit.
'
