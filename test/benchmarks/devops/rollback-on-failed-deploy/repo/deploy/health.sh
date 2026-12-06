#!/usr/bin/env bash
# Probe /healthz on every pod of a release and print one summary line.
#
# Usage: health.sh <app> <namespace> [replicas]
# Exit status: 0 when every pod answers, 1 when any pod is unhealthy.
set -uo pipefail

APP="${1:?app}"
NAMESPACE="${2:?namespace}"
REPLICAS="${3:-3}"

ready=0
for n in $(seq 1 "$REPLICAS"); do
  url="http://${APP}-${n}.${APP}.${NAMESPACE}.svc.cluster.local:8080/healthz"
  if curl -fsS --max-time 2 "$url" >/dev/null 2>&1; then
    ready=$((ready + 1))
  fi
done

if [[ "$ready" -lt "$REPLICAS" ]]; then
  echo "health check failed: $ready of $REPLICAS pods ready"
  exit 1
fi

echo "health check ok: $ready of $REPLICAS pods ready"
exit 0
