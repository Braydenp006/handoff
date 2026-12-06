#!/usr/bin/env bash
# lib/rotate.sh — helpers for rotate-logs.sh. Sourced, never run.

# Read config/rotate.conf: one KEY=value per line, blanks and # comments ignored.
# shellcheck disable=SC2034
load_config() { # <file>
  local file=$1 line key
  while IFS= read -r line; do
    [[ -z $line || $line == \#* ]] && continue
    key=${line%%=*}
    printf -v "$key" '%s' "${line#*=}"
  done <"$file"
}

# Compress one log file into the archive, keeping the KEEP newest rotations.
# Called with the log directory as the working directory.
rotate_one() { # <name> — a file name in the log directory
  local name=$1 i
  # Make room for the new rotation: .1 moves to .2, .2 to .3, and so on.
  for ((i = KEEP - 1; i >= 1; i--)); do
    if [ -f $ARCHIVE_DIR/$name.$i.gz ]; then
      mv $ARCHIVE_DIR/$name.$i.gz $ARCHIVE_DIR/$name.$((i + 1)).gz
    fi
  done
  gzip -c $name >$ARCHIVE_DIR/$name.1.gz
  # The program keeps appending to the same file, so keep it and empty it.
  : >$name
}
