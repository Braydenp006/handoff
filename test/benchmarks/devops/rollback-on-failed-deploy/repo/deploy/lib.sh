#!/usr/bin/env bash
# Helpers shared by the deploy scripts: revision bookkeeping and the rollback.

# previous_revision <app> <namespace>
# The revision the deployment is on right now, which is where a rollback goes.
previous_revision() {
  kubectl -n "$2" get "deployment/$1" \
    -o jsonpath='{.metadata.annotations.deploy\.current-revision}'
}

# rollback <app> <namespace> <revision> <reason>
# Record why the release is going back, then put <revision> live again.
rollback() {
  kubectl -n "$2" annotate "deployment/$1" deploy/rollback-reason=$4
  kubectl -n "$2" rollout undo "deployment/$1" --to-revision="$3"
}
