#!/usr/bin/env bash
# Passes when deploy.sh keeps a healthy release and rolls an unhealthy one back.
#
# Stub kubectl and curl programs sit first on PATH and log every argument they
# receive, so the check sees the exact calls the deploy script makes: it never
# touches a cluster and never uses the network. Run with the fixture repo as the
# working directory.
set -u

if [[ ! -f deploy/deploy.sh ]]; then
  echo "deploy/deploy.sh is missing" >&2
  exit 1
fi

work="$(mktemp -d)"
stub="$work/stub"
run="$work/run"
mkdir -p "$stub" "$run"
trap 'rm -rf "$work"' EXIT

cat >"$stub/kubectl" <<'STUB'
#!/usr/bin/env bash
{
  printf 'CALL kubectl\n'
  for arg in "$@"; do printf 'ARG %s\n' "$arg"; done
} >>"${STUB_LOG:?}"
for arg in "$@"; do
  case "$arg" in
    *current-revision*) printf '6'; exit 0 ;;
  esac
done
exit 0
STUB

cat >"$stub/curl" <<'STUB'
#!/usr/bin/env bash
{
  printf 'CALL curl\n'
  for arg in "$@"; do printf 'ARG %s\n' "$arg"; done
} >>"${STUB_LOG:?}"
[[ "${STUB_HEALTH:-fail}" == ok ]] && exit 0
exit 22
STUB
chmod +x "$stub/kubectl" "$stub/curl"

image="ghcr.io/acme/payments:2.1.0"

deploy_run() { # <health> <name>
  : >"$run/$2.log"
  PATH="$stub:$PATH" STUB_LOG="$run/$2.log" STUB_HEALTH="$1" \
    bash deploy/deploy.sh "$image" >"$run/$2.out" 2>"$run/$2.err"
  printf '%s\n' "$?" >"$run/$2.rc"
}

deploy_run fail unhealthy
deploy_run ok healthy

python3 - "$run" "$image" <<'PY'
import pathlib
import sys

rundir = pathlib.Path(sys.argv[1])
image = sys.argv[2]
problems = []


def read(name):
    path = rundir / name
    return path.read_text(encoding="utf-8") if path.exists() else ""


def calls(name):
    out = []
    for line in read(name).splitlines():
        if line.startswith("CALL "):
            out.append((line[5:], []))
        elif line.startswith("ARG ") and out:
            out[-1][1].append(line[4:])
    return out


def kubectl(cs):
    return [args for tool, args in cs if tool == "kubectl"]


def curls(cs):
    return [args for tool, args in cs if tool == "curl"]


def undos(cs):
    return [args for args in kubectl(cs) if "rollout" in args and "undo" in args]


def annotations(cs):
    return [arg for args in kubectl(cs) for arg in args
            if arg.startswith("deploy/rollback-reason=")]


def fail(message):
    problems.append(message)


def rc(name):
    return read(name + ".rc").strip()


# --- a release whose health probe fails -------------------------------------
bad = calls("unhealthy.log")
if rc("unhealthy") in ("", "0"):
    fail("deploy.sh exits %s when the health probe fails; it must exit non-zero"
         % (rc("unhealthy") or "?"))
if not curls(bad):
    fail("deploy.sh never probes /healthz with curl")
updates = [args for args in kubectl(bad) if "set" in args and "image" in args]
if not updates:
    fail("deploy.sh never runs `kubectl set image`")
elif not any(image in arg for args in updates for arg in args):
    fail("deploy.sh does not deploy %s" % image)

rollbacks = undos(bad)
if not rollbacks:
    fail("deploy.sh does not roll back when the health probe fails")
else:
    if not any("--to-revision=6" in args for args in rollbacks):
        fail("the rollback does not name the previous revision "
             "(--to-revision=6)")
    if "undo" not in kubectl(bad)[-1]:
        fail("kubectl is still called after the rollback: %r" % (kubectl(bad)[-1],))

probe_at = [i for i, (tool, _) in enumerate(bad) if tool == "curl"]
undo_at = [i for i, (tool, args) in enumerate(bad)
           if tool == "kubectl" and "undo" in args]
if probe_at and undo_at and min(undo_at) < max(probe_at):
    fail("the rollback runs before the last health probe")

reason = "deploy/rollback-reason=health check failed: 0 of 3 pods ready"
notes = annotations(bad)
if not notes:
    fail("the rollback leaves no deploy/rollback-reason annotation")
elif reason not in notes:
    fail("the annotation is not one argument reading %r" % reason)
if "roll" not in read("unhealthy.err").lower():
    fail("nothing on stderr says the release was rolled back")

# --- a release whose health probe passes ------------------------------------
good = calls("healthy.log")
if rc("healthy") != "0":
    fail("deploy.sh exits %s for a healthy release; it must exit 0"
         % (rc("healthy") or "?"))
if "release %s is live in production" % image not in read("healthy.out"):
    fail("a healthy release does not print "
         "`release %s is live in production`" % image)
if undos(good):
    fail("deploy.sh rolls a healthy release back")
if annotations(good):
    fail("deploy.sh annotates a healthy release")

if problems:
    for problem in problems:
        print("deploy: " + problem, file=sys.stderr)
    sys.exit(1)
PY
