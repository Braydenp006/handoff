# Task: transcribe the deployment diagram into services.json

Category: vision

Scope: services.json

Read only: architecture.png, services.json

Do not touch: architecture.png.

`architecture.png` is the deployment topology. Every arrow points **from the caller to its
dependency**; the legend in the image repeats this.

Rewrite `services.json` as:

```json
{"services": [{"name": "...", "port": 8080, "depends_on": ["..."]}]}
```

Include every service in the diagram exactly once. `port` is the number written under the
service name, or `null` when the diagram gives none. `depends_on` is the list of services the
arrows from that service point at. Sort the services by `name`, sort each `depends_on` list
alphabetically, and add no other fields. Do not transcribe the protocol labels on the arrows.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
