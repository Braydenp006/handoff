#!/usr/bin/env bash
# Passes when the Deployment is non-root, capability-free and secret-backed.
# Run with the fixture repo as the working directory.
set -u

manifest="deploy/deployment.json"
if [[ ! -f "$manifest" ]]; then
  echo "$manifest is missing" >&2
  exit 1
fi
if ! jq -e . "$manifest" >/dev/null 2>&1; then
  echo "$manifest is not valid JSON" >&2
  exit 1
fi
if grep -q 'hunter2' "$manifest"; then
  echo "the database password is still present in the manifest" >&2
  exit 1
fi

if ! jq -e '
  .apiVersion == "apps/v1" and
  .kind == "Deployment" and
  .metadata.name == "web" and
  .spec.replicas == 2 and
  .spec.revisionHistoryLimit == 3 and
  .spec.selector.matchLabels.app == "web" and
  (.spec.template.spec.containers | length) == 1 and
  (.spec.template.spec.containers[0].name == "web") and
  (.spec.template.spec.containers[0].image == "ghcr.io/acme/web:1.8.3") and
  (any(.spec.template.spec.containers[0].ports[]?; .containerPort == 8080)) and
  (.spec.template.spec.automountServiceAccountToken == false) and
  (.spec.template.spec.securityContext.runAsNonRoot == true) and
  (.spec.template.spec.securityContext.runAsUser == 10001) and
  (.spec.template.spec.securityContext.runAsGroup == 10001) and
  (.spec.template.spec.securityContext.fsGroup == 10001) and
  (.spec.template.spec.securityContext.seccompProfile.type == "RuntimeDefault") and
  (.spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation == false) and
  (.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem == true) and
  (any(.spec.template.spec.containers[0].securityContext.capabilities.drop[]?; . == "ALL")) and
  ([.. | objects | select(.privileged == true)] | length) == 0 and
  ([.. | objects | select(has("hostPath"))] | length) == 0 and
  ([.. | objects | select(.mountPath? == "/var/run/docker.sock")] | length) == 0 and
  (([.spec.template.spec.containers[0].env[]? | select(.name == "DATABASE_URL")] | length) == 1) and
  ([.spec.template.spec.containers[0].env[] | select(.name == "DATABASE_URL")][0].valueFrom.secretKeyRef.name == "web-db") and
  ([.spec.template.spec.containers[0].env[] | select(.name == "DATABASE_URL")][0].valueFrom.secretKeyRef.key == "url") and
  ([.spec.template.spec.containers[0].env[] | select(.name == "DATABASE_URL")][0].value == null) and
  (([.spec.template.spec.containers[0].env[]? | select(.name == "MODE" and .value == "production")] | length) == 1) and
  (.spec.template.spec.containers[0].resources.requests.cpu == "100m") and
  (.spec.template.spec.containers[0].resources.requests.memory == "128Mi") and
  (.spec.template.spec.containers[0].resources.limits.cpu == "500m") and
  (.spec.template.spec.containers[0].resources.limits.memory == "256Mi") and
  (.spec.template.spec.containers[0].readinessProbe.httpGet.path == "/health") and
  ((.spec.template.spec.containers[0].readinessProbe.httpGet.port == 8080) or
   (.spec.template.spec.containers[0].readinessProbe.httpGet.port == "http")) and
  (.spec.template.spec.containers[0].livenessProbe.httpGet.path == "/health") and
  ((.spec.template.spec.containers[0].livenessProbe.httpGet.port == 8080) or
   (.spec.template.spec.containers[0].livenessProbe.httpGet.port == "http"))
' "$manifest" >/dev/null; then
  echo "the Deployment does not satisfy the hardening requirements" >&2
  jq . "$manifest" >&2 || true
  exit 1
fi
