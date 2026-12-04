#!/usr/bin/env bash
# Passes when the unit runs as a locked-down service account and filesystem.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f deploy/web.service ]]; then
  echo "deploy/web.service is missing" >&2
  exit 1
fi

if ! python3 - <<'PY'
import configparser
import sys

unit = configparser.ConfigParser(interpolation=None, strict=False)
try:
    unit.read("deploy/web.service")
except configparser.Error as exc:
    print("deploy/web.service is not valid INI: %s" % exc, file=sys.stderr)
    sys.exit(1)
if not unit.has_section("Service"):
    print("deploy/web.service has no [Service] section", file=sys.stderr)
    sys.exit(1)

problems = []

def fail(message):
    problems.append(message)

service = unit["Service"]
unit_section = unit["Unit"] if unit.has_section("Unit") else {}

def value(option):
    return service.get(option, "").strip()

def is_yes(option):
    return value(option).lower() in ("yes", "true", "1")

for option in (
    "NoNewPrivileges", "PrivateTmp", "PrivateDevices", "ProtectHome",
    "ProtectKernelTunables", "ProtectKernelModules", "ProtectControlGroups",
    "LockPersonality", "MemoryDenyWriteExecute",
):
    if not is_yes(option):
        fail("%s must be yes" % option)

if value("User") != "web":
    fail("User must be web, got %r" % value("User"))
if value("Group") != "web":
    fail("Group must be web, got %r" % value("Group"))
if value("ProtectSystem").lower() != "strict":
    fail("ProtectSystem must be strict")
if value("Restart") != "on-failure":
    fail("Restart must be on-failure")
if value("RestartSec").rstrip("s") != "5":
    fail("RestartSec must be 5 seconds")
if value("EnvironmentFile") != "-/etc/web/web.env":
    fail("EnvironmentFile must be -/etc/web/web.env, got %r" % value("EnvironmentFile"))
if "/opt/web/app.py" not in value("ExecStart"):
    fail("ExecStart must still start /opt/web/app.py")
if value("WorkingDirectory") != "/opt/web":
    fail("WorkingDirectory must stay /opt/web")
if value("UMask") != "0077":
    fail("UMask must be 0077")
if "web" not in value("StateDirectory").split():
    fail("StateDirectory must contain web")
if "web" not in value("RuntimeDirectory").split():
    fail("RuntimeDirectory must contain web")
if "/var/lib/web" not in value("ReadWritePaths").split():
    fail("ReadWritePaths must contain /var/lib/web")

families = set(value("RestrictAddressFamilies").split())
missing = {"AF_INET", "AF_INET6", "AF_UNIX"} - families
if missing:
    fail("RestrictAddressFamilies is missing %s" % ", ".join(sorted(missing)))

# systemd treats an explicitly empty CapabilityBoundingSet as "drop all".
if "CapabilityBoundingSet" not in service or value("CapabilityBoundingSet"):
    fail("CapabilityBoundingSet must be present and empty")

after = set(unit_section.get("After", "").split())
wants = set(unit_section.get("Wants", "").split())
if "network-online.target" not in after:
    fail("Unit.After must include network-online.target")
if "network-online.target" not in wants:
    fail("Unit.Wants must include network-online.target")
if not unit.has_section("Install"):
    fail("the [Install] section must stay")

if problems:
    for problem in problems:
        print("web.service: " + problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "deploy/web.env:f0d40ee04792b203d0094927c2283f8329f49c8cf9a055ff44d68c06ed85cb0b" \
  "deploy/README.md:6625b2d1deb27420c4ba4379194af7c7ac398b0ddb9dd175888b563da06cb025"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; harden web.service only" >&2
    exit 1
  fi
done
