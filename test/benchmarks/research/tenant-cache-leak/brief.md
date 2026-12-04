# Task: investigate the cross-tenant name leak

Category: research

Scope: cache.py, ROOTCAUSE.json

Read only: cache.py, service.py, db.py, test_service.py

Do not touch: service.py, db.py, test_service.py.

A production report says a user in tenant `beta` occasionally sees the name of a user from
tenant `alpha` with the same numeric id. The visible tests in `test_service.py` pass, so the
leak only shows up when two tenants share the process and the cache is warm.

Investigate the code, reproduce the leak, and:

1. write `ROOTCAUSE.json`:

   ```json
   {
     "file": "cache.py",
     "line": 0,
     "function": "get_user",
     "explanation": "..."
   }
   ```

`0` is a placeholder: use the line in the original `cache.py` that creates the bad cache entry
(within two lines is accepted). The explanation must name the tenant and the cache key and say
why one tenant can read another's user.

2. fix the leak in `cache.py` so it is impossible for one tenant's connection
   to serve another tenant's user, while repeated lookups for the same tenant
   still hit the cache (no extra SQL query). Keep `service.py`'s signature and
   the visible tests unchanged.

`db.connect(tenant)` attaches the tenant name to the connection; use that. Run `python3 -m
unittest -q test_service` before and after.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
