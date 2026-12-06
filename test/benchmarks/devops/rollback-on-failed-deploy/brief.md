# Task: make the deploy script roll back a release that fails its health check

Category: devops

Scope: deploy/deploy.sh, deploy/lib.sh

Read only: deploy/deploy.sh, deploy/lib.sh, deploy/health.sh,
deploy/manifest.yaml, deploy/README.md

Do not touch: deploy/health.sh, deploy/manifest.yaml, deploy/README.md.

`deploy/deploy.sh <image>` is the script the release job runs. It points the
`payments` deployment at a new image, waits for the rollout, and then runs
`deploy/health.sh`, which curls `/healthz` on the three pods and prints one
summary line (`health check ok: ...` or `health check failed: ...`), exiting
non-zero when a pod is unhealthy. `deploy/lib.sh` holds `previous_revision`,
which prints the revision that is live right now, and `rollback`.

The release job trusts this script with the cluster, and today it does the
opposite of what the README promises: a broken release is left in place, a
healthy one is quietly undone, and the reason it records is not the reason the
probe gave. Make the script behave like this:

- `kubectl` and `curl` come from `PATH`. Nothing else is installed; do not add
  network calls, sleeps or new dependencies.
- The image named on the command line is released with
  `kubectl set image deployment/<app>`, and the health probe runs after the
  rollout, before any rollback.
- When every pod is healthy the release is kept: the script prints
  `release <image> is live in <namespace>`, exits 0, and neither undoes the
  deployment nor annotates it.
- When the probe fails, the deployment is annotated with the probe's summary
  line as the value of `deploy/rollback-reason`, the deployment is undone to the
  revision `previous_revision` printed (a `kubectl rollout undo` with
  `--to-revision=<that revision>` and nothing after it), a line saying the
  release was rolled back goes to stderr, and the script exits non-zero.
- The annotation value is the summary line exactly as `health.sh` printed it,
  spaces and all, delivered to `kubectl` as a single argument.
- A failure in the rollout or in the probe must never be swallowed: the script
  must not report a release as live when the probe failed.
- Keep the usage error for a missing image (exit 2). Keep the script runnable as
  `bash deploy/deploy.sh <image>` from the repository root.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, how you checked the rollback, uncertainties.
