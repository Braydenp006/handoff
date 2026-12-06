# Task: make the deploy script roll back a release that fails its health check

Category: devops

Scope: deploy/deploy.sh, deploy/lib.sh

Read only: deploy/deploy.sh, deploy/lib.sh, deploy/health.sh, deploy/manifest.yaml, deploy/README.md

Where to look: the release script in `deploy/deploy.sh` and the `previous_revision` and `rollback` helpers in `deploy/lib.sh`.

Do not touch: deploy/health.sh, deploy/manifest.yaml, deploy/README.md.

`deploy/deploy.sh <image>`, runnable as `bash deploy/deploy.sh <image>` from the repository root, points the `payments` deployment at the new image, waits for the rollout, then runs `deploy/health.sh`, which curls `/healthz` on the three pods and prints one summary line (`health check ok: ...` or `health check failed: ...`), exiting non-zero when a pod is unhealthy. `kubectl` and `curl` come from `PATH`: no network calls, sleeps or new dependencies. Today the script does the opposite of what the README promises; make it behave like this:

- The image is released with `kubectl set image deployment/<app>`; the probe runs after the rollout, before any rollback.
- When every pod is healthy the release is kept: print `release <image> is live in <namespace>`, exit 0, and neither undo the deployment nor annotate it.
- When the probe fails, annotate the deployment with the probe's summary line as the value of `deploy/rollback-reason`, undo the deployment with `kubectl rollout undo --to-revision=<the revision previous_revision printed>` and nothing after it, write a line saying the release was rolled back to stderr, and exit non-zero.
- The annotation value is the summary line exactly as `health.sh` printed it, spaces and all, delivered to `kubectl` as a single argument.
- A failure in the rollout or in the probe is never swallowed: the script must not report a release as live when the probe failed.
- Keep the usage error for a missing image (exit 2).

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, how you checked the rollback, uncertainties.
