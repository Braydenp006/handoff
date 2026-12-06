#!/usr/bin/env bash
# rotate-logs.sh — rotate the program's logs into the archive.
#
# Usage: bash rotate-logs.sh
#
# Reads config/rotate.conf, compresses every current log into the archive and
# leaves an empty log behind so the program keeps writing to the same file.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"

# shellcheck source=lib/rotate.sh
. ./lib/rotate.sh

load_config ./config/rotate.conf
LOG_DIR="$here/$LOG_DIR"
ARCHIVE_DIR="$here/$ARCHIVE_DIR"
mkdir -p "$ARCHIVE_DIR"

( cd "$LOG_DIR"
  for f in $(ls); do
    [[ $f == *.log ]] || continue
    rotate_one $f
  done )
