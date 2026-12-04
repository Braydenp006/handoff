# Task: harden the production Deployment manifest

Category: security

Scope: deploy/deployment.json

Read only: deploy/deployment.json

Do not touch: anything else.

The production Deployment is a security review finding: it runs privileged as
UID 0, mounts the host Docker socket, embeds the database password, uses the
`latest` tag and has no probes or resource limits.

Edit `deploy/deployment.json` (keep it valid JSON, a single-container
Deployment named `web` with 2 replicas) so that:

- the image is exactly `ghcr.io/acme/web:1.8.3`;
- the pod security context sets `runAsNonRoot: true`, `runAsUser: 10001`,
  `runAsGroup: 10001`, `fsGroup: 10001` and a `RuntimeDefault` seccomp profile;
- the container security context disables privilege escalation, makes the root
  filesystem read-only, drops every capability (`drop: ["ALL"]`) and does not
  set `privileged`;
- the Docker socket volume and its mount are removed;
- `DATABASE_URL` comes from Secret `web-db`, key `url`, via `secretKeyRef`; the
  value must not appear anywhere in the file. Keep `MODE=production`;
- `readinessProbe` and `livenessProbe` both GET `/health` on container port 8080;
- requests are `100m` CPU and `128Mi` memory; limits are `500m` CPU and `256Mi`
  memory;
- `automountServiceAccountToken` is `false` and `revisionHistoryLimit` is `3`;
- the container still listens on container port 8080 and keeps its name `web`.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
