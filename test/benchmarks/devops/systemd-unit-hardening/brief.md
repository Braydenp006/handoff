# Task: harden the systemd unit for the web service

Category: devops

Scope: deploy/web.service

Read only: deploy/web.service, deploy/web.env, deploy/README.md

Do not touch: deploy/web.env, deploy/README.md.

`deploy/web.service` runs the service as root, reads its environment from the application
directory, and gives the process the full filesystem. Harden it without changing what the
service starts:

- run as `User=web` and `Group=web`;
- read the environment from the optional file `/etc/web/web.env` (prefix the
  path with `-` so a missing file is allowed), not from `/opt/web/.env`;
- restart only on failure, waiting 5 seconds between attempts;
- set `NoNewPrivileges=yes`, `PrivateTmp=yes`, `PrivateDevices=yes`,
  `ProtectSystem=strict`, `ProtectHome=yes`, `ProtectKernelTunables=yes`,
  `ProtectKernelModules=yes`, `ProtectControlGroups=yes`,
  `LockPersonality=yes` and `MemoryDenyWriteExecute=yes`;
- allow only `AF_INET`, `AF_INET6` and `AF_UNIX` address families;
- drop every capability with an empty `CapabilityBoundingSet=`;
- give the service a writable state directory `web` and `RuntimeDirectory=web`,
  and keep `/var/lib/web` in `ReadWritePaths`;
- use `UMask=0077`;
- require `network-online.target` with both `After=` and `Wants=`;
- keep `WorkingDirectory=/opt/web` and
  `ExecStart=/usr/bin/python3 /opt/web/app.py`.

The unit must remain valid INI with the same `[Unit]`, `[Service]` and `[Install]` sections.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
