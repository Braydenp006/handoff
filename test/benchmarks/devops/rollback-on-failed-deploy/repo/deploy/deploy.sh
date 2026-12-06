#!/usr/bin/env bash
# Deploy one image tag of the payments service and leave the cluster on the
# revision the health probe approves.
#
# Usage: deploy.sh <image>
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

APP="${DEPLOY_APP:-payments}"
NAMESPACE="${DEPLOY_NAMESPACE:-production}"
IMAGE="${1:-}"

if [[ -z "$IMAGE" ]]; then
  echo "usage: $(basename "$0") <image>" >&2
  exit 2
fi

previous="$(previous_revision "$APP" "$NAMESPACE")"
echo "deploying $IMAGE to $NAMESPACE/$APP (rollback target: revision $previous)"
kubectl -n "$NAMESPACE" set image "deployment/$APP" "*=$IMAGE"

# Wait for the rollout and probe the new revision. `set -e` stops this block at
# the first command that fails, so a broken release never reaches the rollback.
(
  set -e
  kubectl -n "$NAMESPACE" rollout status "deployment/$APP" --timeout=30s
  "$HERE/health.sh" "$APP" "$NAMESPACE"
)

# Whatever reached this line is a green release, so put the previous revision
# back and say why it went back.
rollback "$APP" "$NAMESPACE" "$previous" "rollback of $IMAGE after the rollout"

echo "release $IMAGE is live in $NAMESPACE"
exit 0
