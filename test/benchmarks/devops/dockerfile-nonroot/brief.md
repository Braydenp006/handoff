# Task: make the production image small, cached and non-root

Category: devops

Scope: Dockerfile, .dockerignore

Read only: Dockerfile, app.py, requirements.txt, tests/test_app.py

Do not touch: app.py, requirements.txt, tests/test_app.py.

The service is a standard-library HTTP server. Its current image is a review
finding: it runs as root, bakes `DEBUG=1` and the developer `.env` into the
image, and re-installs dependencies whenever any source file changes.

Rewrite `Dockerfile` and add `.dockerignore` so the image:

- uses `python:3.12-slim` as its only base image;
- copies `requirements.txt` and installs it with
  `pip install --no-cache-dir` before copying the rest of the source;
- creates a user with UID 10001 and runs the container as that user;
- never sets `DEBUG` and never copies `.env`;
- has a `HEALTHCHECK` that fetches `http://127.0.0.1:8000/health` with Python;
- starts the service with the exec-form `CMD ["python", "app.py"]`.

`.dockerignore` must ignore `.env`, `.git`, `__pycache__` and `tests`, each on
its own line. Do not change the application or its tests.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
