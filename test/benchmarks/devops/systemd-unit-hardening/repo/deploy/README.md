# Deploying the web frontend

1. Copy the application to `/opt/web`.
2. Install the unit:

       sudo cp deploy/web.service /etc/systemd/system/web.service
       sudo systemctl daemon-reload
       sudo systemctl enable --now web

3. The environment file currently lives next to the application at
   `/opt/web/.env`. The service account needs to read it.

The service listens on `APP_PORT` (8000 by default).
