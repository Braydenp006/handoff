# planner

A tiny job planner. It reads a plan (one job name per line), runs the jobs on a
few worker threads, and keeps two things in step:

- one shared table of what is happening, `RUNS` in `planner/state.py`;
- an audit trail, written through the single hook in `planner/audit.py`.

## Profiles

`FOO` names the profile, and the profile fixes the wall clock budget of one job.
The table of profiles lives in `planner/config.py`.

## Running

    python3 -m planner.cli plan.txt --workers 8
    python3 -m unittest discover -s tests
    python3 tools/probe.py

`tools/probe.py` is a scratch tool: it runs the package and prints what it
actually did.
