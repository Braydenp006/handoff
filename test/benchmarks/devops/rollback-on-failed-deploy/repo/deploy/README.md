# payments deploy

`deploy.sh <image>` is what the release job runs: it points the `payments`
deployment at a new image, waits for the rollout, and then calls `health.sh`,
which curls `/healthz` on every pod and prints one summary line.

A release that is healthy stays where it is. A release that is not healthy is
annotated with the reason and put back on the revision that was live before the
deploy (`--to-revision`), so the cluster never keeps a broken revision.

`manifest.yaml` is the deployment the script talks to; `lib.sh` holds the
revision lookup and the rollback itself.
