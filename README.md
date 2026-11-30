# Nexinx ePaper: DevOps

This repository runs the whole Nexinx ePaper platform, for development and production. It manages electronic shelf labels (ESL, ePaper displays):
- products and prices
- label templates
- store areas and racks
- base stations and users

Label images are rendered on the server and delivered to the base stations (eStations) over **MQTT**.

## Repositories

Clone all repositories into the same parent folder:

```
nexinx/
  nexinx-api/       FastAPI backend + ESL worker (Python)
  nexinx-webui/     platform web app (React)
  nexinx-mqtt/      Mosquitto broker image and configs
  nexinx-website/   public marketing website (React)
  nexinx-app/       mobile app for Android and iOS (Flutter); see its README
  nexinx-devops/    this repo: docker compose for dev and production
```

The compose files build from `../nexinx-*`, so the folder names must match.

## Development

You need Docker Desktop, nothing else.

```bash
cd nexinx-devops
docker compose -f docker-compose.dev.yml up --build
```

| What | URL |
|---|---|
| App UI | http://localhost:5173. Sign in with `admin@example.com` / `Passw0rd1` (the super admin) |
| Website | http://localhost:5174 |
| API docs | http://localhost:8000/docs |
| PostgreSQL | `localhost:5432`, user/password/db `epaper` |
| pgAdmin (database browser) | http://localhost:5050. No login; see [Browse the database](#browse-the-database-pgadmin) |
| MQTT (anonymous) | `localhost:9080` |

Everything runs from your working copies with hot reload:
- **API:** uvicorn reloads on changes in `nexinx-api/app`, and migrations run on start.
- **Worker:** restarts when a Python file changes.
- **Web UI and website:** Vite hot module replacement.
- **Containers:** `node_modules` lives in container volumes, so Windows installs and Linux containers never mix.

Useful commands:

```bash
# Demo data (areas, racks, templates, products, labels)
docker compose -f docker-compose.dev.yml exec api python -m app.scripts.seed

# New migration after changing models
docker compose -f docker-compose.dev.yml exec api alembic revision --autogenerate -m "describe change"

# Logs of one service
docker compose -f docker-compose.dev.yml logs -f worker

# Start only part of the stack, e.g. backend for a natively running UI
docker compose -f docker-compose.dev.yml up db mqtt api worker

# Reset everything, including the database
docker compose -f docker-compose.dev.yml down -v
```

The dev settings live in `docker-compose.dev.yml` itself. Development doesn't need a `.env` file, and the production `.env` is never used for development.
- To change a port, set it in a `.env` file next to the compose file: `DEV_DB_PORT`, `DEV_MQTT_PORT`, `DEV_API_PORT`, `DEV_WEBUI_PORT`, `DEV_WEBSITE_PORT` or `DEV_PGADMIN_PORT`.
- **Without hardware:** a station appears on the Base stations page once something publishes a heartbeat to `/estation/<ID>/heartbeat` on `localhost:9080`. The worker shows "Connected" there when the broker is reachable.

### Browse the database (pgAdmin)

pgAdmin starts with the dev stack at **http://localhost:5050**. It is in the dev stack only, never in production.

- **No pgAdmin login:** it runs in desktop mode.
- **Already connected:** the dev database is registered as **nexinx dev (epaper)**, with its password, from `pgadmin/servers.json`.
- **To look at data:** open *Servers → nexinx dev (epaper) → Databases → epaper → Schemas → public → Tables*. Right-click a table → *View/Edit Data*, or use *Tools → Query Tool* for SQL.

Useful tables:

| Table | Contains |
|---|---|
| `labels` | one row per ePaper label: tag ID, size, product, template, rack slot, status |
| `push_jobs` | every image sent to a label: status, token, attempts, the base station's result |
| `products`, `templates`, `racks`, `areas` | the master data |
| `base_stations` | stations with their last heartbeat |
| `users`, `user_sessions` | accounts, approval and lockout state, sign-in sessions |
| `activity_logs` | who changed what |

Editing rows here skips the API's checks: no label re-send, no validation. Prefer the app for changes, and use pgAdmin mainly to look.

pgAdmin's own settings live in the `pgadmin_data` volume. `pgadmin/servers.json` is only read when that volume is new. After changing it, remove the pgAdmin container and its volume (`nexinx-dev_pgadmin_data`), then start the stack again.

Prefer a desktop client (DBeaver, DataGrip, psql)? Connect it to `localhost:5432` with `epaper` / `epaper`.

### Tests and checks

```bash
cd ../nexinx-api     && .venv/Scripts/python -m pytest && .venv/Scripts/ruff check .
cd ../nexinx-webui   && npx tsc -b && npm run lint && npm run build
cd ../nexinx-website && npm run build
```

The API tests use SQLite and a fake MQTT client, so they need neither Docker nor a broker.

## Production

The platform runs today as a **Docker Compose stack on a single VM**. The same container images can later move to **Kubernetes**; [Moving to Kubernetes](#moving-to-kubernetes) lists what changes.

### What runs

| Service | Image from | Replicas | State | Reached by |
|---|---|---|---|---|
| `db` | `postgres:17-alpine` | 1 | volume `pgdata` | internal only |
| `mosquitto` | `../nexinx-mqtt` | 1 | volume `mqttdata` | base stations, port `MQTT_PUBLIC_PORT` (1883) |
| `api` | `../nexinx-api` | 1+ | volume `media` (product images) | internal, via `web` |
| `worker` | `../nexinx-api` | **exactly 1** | none | internal |
| `web` | `../nexinx-webui` | 1+ | none | HTTPS proxy → port `HTTP_PORT` (8080) |
| `website` | `../nexinx-website` | 1+ | none | HTTPS proxy → port `WEBSITE_PORT` (8081) |

`web` serves the app and forwards `/api` to `api`, so the browser talks to one origin. The API never needs to be exposed on its own.

### Automated single node on Hetzner (nexinx.de)

`terraform-sn/` creates the server, cloud firewall and DNS. `ansible-sn/` sets up the server and deploys the stack behind Caddy, which gets the HTTPS certificates itself. [`scripts/deploy-sn.sh`](scripts/deploy-sn.sh) runs both.

| URL | What |
|---|---|
| `https://nexinx.de` (`www.` redirects) | website |
| `https://app.nexinx.de` | platform (web UI + API) |
| `mqtt.nexinx.de:1883` | base stations |

**You need:**
- Docker. Terraform and Ansible are used when installed; otherwise they run in containers, so Git Bash on Windows works.
- An SSH key (`~/.ssh/id_ed25519`). If you don't have one, create it with `ssh-keygen -t ed25519`.
- A Hetzner Cloud API token with read and write access. Create it under Project → Security → API tokens.

**First time:**

```bash
cd nexinx-devops
cp terraform-sn/terraform.tfvars.example terraform-sn/terraform.tfvars   # paste the token
scripts/deploy-sn.sh infra    # server, firewall, DNS zone; prints the nameservers
```

1. **Mail records.** At your registrar, look at the current DNS records for nexinx.de first. If the domain receives email, copy its MX and TXT records into `extra_records` in `terraform.tfvars`, then run `infra` again. Switching nameservers replaces the old DNS.
2. **Nameservers.** At the registrar, set the domain's nameservers to the ones printed by `infra`. Propagation can take a few hours.
   - **Namecheap:** open Domain List → nexinx.de → Manage. Under **Nameservers**, choose **Custom DNS** and enter the printed names (usually `hydrogen.ns.hetzner.com`, `oxygen.ns.hetzner.com`, `helium.ns.hetzner.de`). Save with the green ✓.
   - **Do this only after `infra` has run.** Custom DNS pointing at an empty zone takes the domain offline.
   - Namecheap's own records and email forwarding (Advanced DNS) stop applying once the nameservers change. Copy anything you still need into `extra_records` first.
3. **Deploy:**

   ```bash
   scripts/deploy-sn.sh deploy
   ```

   The first run takes about 10–15 minutes. It updates the OS and installs Docker. It then uploads your local `nexinx-api`, `-webui`, `-mqtt`, `-website` and `-devops` folders, builds the images on the server and starts everything.
4. **Passwords.** These are generated on the first run and saved in `ansible-sn/secrets/` (git-ignored). **Copy that folder into your password manager.**

   | File | Used for |
   |---|---|
   | `first_admin_password` | sign in as `admin@nexinx.de` |
   | `mqtt_station_password` | base stations log in as user `station` on `mqtt.nexinx.de:1883` |

   The database, `SECRET_KEY` and the platform's MQTT login have their own files in the same folder.

**Every release:**

```bash
scripts/deploy-sn.sh deploy --tags app   # upload code, rebuild, restart (database and volumes stay)
```

Deploys ship what is in your local folders, including uncommitted changes. Commit first, so you know what is live.

**Day to day:**

| Command | Does |
|---|---|
| `scripts/deploy-sn.sh status` | container status |
| `scripts/deploy-sn.sh logs api` | follow one service's logs (`worker`, `web`, `caddy`, `mosquitto`…) |
| `scripts/deploy-sn.sh backup` | backup now |
| `scripts/deploy-sn.sh ssh` | shell on the server; `nexinx-compose …` there is docker compose with the production files |

**Backups.** Two kinds run automatically:
- Every night at 03:15 the server writes a database dump and an archive of the product images to `/opt/nexinx/backups`, and keeps them for 14 days.
- Hetzner backs up the whole server daily and keeps 7 copies. This is `enable_backups` in `terraform.tfvars`.

Both stay inside Hetzner, so also copy `/opt/nexinx/backups` somewhere else now and then.

**Security notes:**
- **Narrow who can connect.** Limit `admin_cidrs` (SSH) and `mqtt_cidrs` (stores) in `terraform.tfvars` to known IPs. Then run `infra` again.
- **MQTT is unencrypted.** It runs on 1883 with a password. Add TLS (8883) before the stations connect over the open internet.
- **The server is protected from deletion.** Terraform refuses to delete it (`prevent_destroy`). The database lives on it.

### Single VM (manual)

The automated setup above does all of these steps. Follow them by hand only for a server somewhere else.

#### 1. Server

- **Size:** 2 vCPU / 4 GB RAM / 40 GB disk is plenty to start (e.g. Hetzner CX22). Label rendering is the heaviest part and runs in the worker.
- **OS:** Ubuntu 24.04 LTS with [Docker Engine and the compose plugin](https://docs.docker.com/engine/install/ubuntu/).
- **DNS:** point these names at the server's public IP:

| Name (example) | Used for |
|---|---|
| `app.example.com` | the platform (web UI + API) |
| `example.com`, `www.example.com` | the public website |
| `mqtt.example.com` | base stations (optional, but stations then survive an IP change) |

#### 2. Firewall

Open only these ports:

| Port | For |
|---|---|
| 22 | SSH (ideally from your own IP only) |
| 80, 443 | HTTPS proxy (80 only redirects and renews certificates) |
| 1883 | base stations (MQTT) |

Use the **cloud provider's firewall** (Hetzner Cloud Firewall, AWS security group). **Docker bypasses `ufw`:** a port published by a container is reachable from the internet even when `ufw` blocks it. That's also why step 4 binds the app ports to `127.0.0.1`.

#### 3. Code and settings

```bash
sudo mkdir -p /opt/nexinx && sudo chown $USER /opt/nexinx && cd /opt/nexinx
for r in nexinx-api nexinx-webui nexinx-mqtt nexinx-website nexinx-devops; do
  git clone git@github.com:<your-org>/$r.git
done
cd nexinx-devops
cp .env.example .env && chmod 600 .env
```

Edit `.env`:

| Setting | Value |
|---|---|
| `POSTGRES_PASSWORD`, `MQTT_PASSWORD`, `MQTT_STATION_PASSWORD` | long random strings: `openssl rand -base64 32` |
| `SECRET_KEY` | `python3 -c "import secrets; print(secrets.token_urlsafe(64))"` |
| `PUBLIC_URL` | `https://app.example.com` |
| `FIRST_ADMIN_EMAIL` / `FIRST_ADMIN_PASSWORD` | the **super admin** (created on first start; the only account that can unblock users) |
| `HTTP_PORT` / `WEBSITE_PORT` | `127.0.0.1:8080` / `127.0.0.1:8081`, so only the HTTPS proxy on this server reaches them |
| `ALLOW_REGISTRATION` | `true` if customers may sign up (they wait for an admin to approve them), otherwise `false` |

Keep `ENVIRONMENT=production` and `COOKIE_SECURE=true`. The API refuses to start in production with a weak `SECRET_KEY` or insecure cookies.

#### 4. Start

```bash
docker compose up -d --build
docker compose ps                 # all services "running", api "healthy"
docker compose logs -f api        # migrations run here on start
```

Sign in at `https://app.example.com` (after step 5) with the super admin. Remove `FIRST_ADMIN_PASSWORD` from `.env` afterwards; it's only used when no super admin exists.

#### 5. HTTPS

Run [Caddy](https://caddyserver.com/docs/install#debian-ubuntu-raspbian) on the host. It gets and renews Let's Encrypt certificates by itself. `/etc/caddy/Caddyfile`:

```caddy
app.example.com {
    encode gzip
    header Strict-Transport-Security "max-age=63072000; includeSubDomains"
    reverse_proxy 127.0.0.1:8080
}

example.com, www.example.com {
    encode gzip
    reverse_proxy 127.0.0.1:8081
}
```

```bash
sudo systemctl reload caddy
```

The `web` container takes the client's real IP and `https` from the proxy's headers (it trusts private networks only). Login rate limits and logs therefore see each visitor, not the proxy.

Camera scanning on phones only works over HTTPS.

#### 6. Base stations

Set on each base station:
- **broker:** `mqtt.example.com` (or the server IP), port `1883`
- **user/password:** `MQTT_STATION_USERNAME` / `MQTT_STATION_PASSWORD`

A station appears on the Base stations page with its first heartbeat. Stations on mobile internet work the same way: they connect out to the server, so the SIM needs no public IP.

MQTT on port 1883 is **not encrypted**. Prefer a VPN or the store's network, or allow 1883 only from the stores' IPs in the firewall. Stations on mobile internet have changing IPs, so for them MQTT over TLS (port 8883) is the way. It isn't in `nexinx-mqtt` yet, and it needs station firmware that supports TLS.

#### 7. Backups

Back up **both** the database and the product images (the database stores only image paths). Example nightly cron job, keeping 14 days:

```bash
#!/bin/sh
# /etc/cron.daily/nexinx-backup
set -e
cd /opt/nexinx/nexinx-devops
D=/var/backups/nexinx/$(date +%F); mkdir -p "$D"
docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"' > "$D/db.dump"
docker compose run --rm --no-deps -T -u root -v /var/backups/nexinx:/backup --entrypoint sh api \
  -c "tar -czf /backup/$(date +%F)/media.tgz -C /data media"
find /var/backups/nexinx -mindepth 1 -maxdepth 1 -mtime +14 -exec rm -rf {} +
```

Copy `/var/backups/nexinx` off the server too (e.g. Hetzner Storage Box or S3 with `rclone`). A backup on the same disk doesn't survive losing the server.

Restore:

```bash
docker compose exec -T db sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists' < db.dump
docker compose run --rm --no-deps -T -u root -v "$PWD":/backup --entrypoint sh api \
  -c "tar -xzf /backup/media.tgz -C /data && chown -R app:app /data/media"
```

Test a restore on a spare VM once. A backup you never restored is a guess.

#### 8. Updates

```bash
cd /opt/nexinx
for r in nexinx-*; do git -C "$r" pull --ff-only; done
cd nexinx-devops
docker compose up -d --build      # rebuilds changed images; migrations run when api starts
docker image prune -f
```

Take a backup first when an update contains database migrations (`nexinx-api/alembic/versions`). To roll back, check out the previous tag in each repo and run `docker compose up -d --build` again. Migrations aren't reversed automatically; restore the backup if a migration has to be undone.

#### Operating notes

- **Worker:** run **exactly one** `worker`. It owns the MQTT client ID, and two would send every label twice. The API can scale out (`WEB_CONCURRENCY` processes per container).
- **Your own broker:** set `MQTT_HOST`/`MQTT_PORT`/`MQTT_USERNAME`/`MQTT_PASSWORD` and start without the bundled one: `docker compose up -d --build db api worker web website`.
- **Health checks:**
  - `GET /health` and `GET /health/ready` (database) on the API
  - `GET /healthz` on both nginx containers
  - the worker writes a heartbeat to the database every 5 s, and the UI shows "ESL worker is not running" when it stops
- **Monitoring:** watch `https://app.example.com/healthz` (web) and `https://app.example.com/api/health` (API + database) from outside, e.g. with Uptime Kuma or UptimeRobot.
- **Logs** are JSON, with a per-request `X-Request-ID`. Docker keeps at most 5 × 20 MB per container: `docker compose logs --since 1h api`.
- **Disk:** keep an eye on `docker system df`. Old images pile up after updates.

### Moving to Kubernetes

The services are already stateless containers with health checks and environment-only configuration, so they map onto Kubernetes directly:

| Compose | Kubernetes |
|---|---|
| `api` | Deployment (2+ replicas) + Service; HPA on CPU. Probes: readiness `/health/ready`, liveness `/health` |
| `worker` | Deployment, **`replicas: 1`, `strategy: Recreate`**, so a rollout never runs two at once |
| `web`, `website` | Deployments + Services; probes on `/healthz` |
| `db` | A managed PostgreSQL (recommended), or a Postgres operator such as CloudNativePG |
| `mosquitto` | Deployment (1 replica) + PVC, exposed with a `LoadBalancer` Service on TCP 1883/8883. Ingress controllers don't carry raw MQTT |
| `.env` | `Secret` (passwords, `SECRET_KEY`) + `ConfigMap` (everything else) |
| Caddy | Ingress (e.g. ingress-nginx) + cert-manager for Let's Encrypt. Route `app.example.com` to `web` and the website hosts to `website` |
| `pgdata`, `media`, `mqttdata` volumes | managed DB / PVCs (see below) |

What has to change first:

1. **Images in a registry.** Compose builds from the sibling folders. Kubernetes needs tagged images, e.g. CI pushing `ghcr.io/<org>/nexinx-api:<git-sha>` from each repo.
2. **Migrations as a Job.** The API runs `alembic upgrade head` on start. With several replicas starting together that races. Run it as a pre-deploy Job (or Helm hook) and start the API without it.
3. **Product images.** `media` is a local folder. With API pods on several nodes it needs a `ReadWriteMany` volume (NFS, CephFS, EFS) or, better, object storage (S3 or compatible), which needs a small change in the API.
4. **Rate limits.** The API's login limiter is in-process, so each pod counts separately. The nginx limit in `web` still applies. For exact limits move it to Redis or the ingress.
5. **MQTT TLS** in `nexinx-mqtt`, since a cluster broker is usually reached over the internet.

Until then, the single VM is simpler to run and to back up, and is enough for many stores. Move when you need zero-downtime updates, several app servers, or failover.

## How it works

```
 Browser / phone ──HTTPS──▶ nginx ──▶ FastAPI (api) ──▶ PostgreSQL ◀── ESL worker ──MQTT──▶ Mosquitto ◀──MQTT── eStation ))) labels
   scan, edit prices                    queues "push jobs"                renders PNG/JPEG,            {prefix}/{station}/taskESL
                                                                          publishes, matches results  {prefix}/{station}/result|heartbeat|message
```

1. A user assigns a product to a label, by scanning or in the UI. The API stores the binding and queues a **push job**.
2. The **worker** (`python -m app.worker`, exactly one instance) renders the label's template with the product data. It uses only the inks the panel supports (black/white plus red or yellow), then encodes and publishes the image.
3. The eStation sends the image to the label by radio and reports back on `/result`. The worker matches the result by Token or TagID and marks the label **Up to date** or **Failed**. Each update is sent **once**: a label with no result is marked failed (never re-sent automatically, to save battery). Users re-send it with *Send again* or *Retry failed*.
4. When product data changes (in the UI, by CSV import or by a scheduled change), every label showing the product is re-sent. Saving a template does the same.

### MQTT protocol (vendor sample: `nexinx-api/exmple-connection/mqtt-publish.py`)

| Direction | Topic | Payload |
|---|---|---|
| platform → station | `/estation/{stationId}/taskESL` | msgpack `[[TagID, Pattern, PageIndex, R, G, B, Times, Token, OldKey, NewKey, Base64Image]]` |
| station → platform | `/estation/{stationId}/result` | msgpack `[stationId, 0, 0, [[TagID, "150", "0AF", RfPower dBm, Battery ×0.1 V, Temperature °C, Token], …]]`, matched back by `Token` / `TagID`. Battery, temperature and signal are stored on the label. The positions are inferred from real results; see `tag_status_from_result()` in `nexinx-api/app/services/esl.py` |
| station → platform | `/estation/{stationId}/heartbeat` | msgpack; stations are **auto-registered** on their first heartbeat |
| station → platform | `/estation/{stationId}/message` | ASCII text |

If your firmware reports results differently, adjust `interpret_result()` in `nexinx-api/app/services/esl.py`. It is the only place that decides success or failure.

### Which base station sends to a label?

1. The station set on the label.
2. Otherwise, an enabled station in the area of the label's rack.
3. Otherwise, the only enabled station, if there is exactly one.

### Which template does a label use?

1. The template set on the label (when assigning).
2. Otherwise, its rack's default template, if the size matches.
3. Otherwise, the newest active template for the label's size.

## Configuration

Main API settings (environment variables; the full list is in `nexinx-api/.env.example`):

| Variable | Default | Meaning |
|---|---|---|
| `MQTT_HOST` / `MQTT_PORT` | `localhost` / `1883` | Broker shared with the stations |
| `MQTT_USERNAME` / `MQTT_PASSWORD` / `MQTT_TLS` | – | Worker credentials, TLS on/off |
| `MQTT_TOPIC_PREFIX` | `/estation` | `{prefix}/{station}/taskESL` etc. |
| `MQTT_AUTO_REGISTER_STATIONS` | `true` | Create stations from their first heartbeat |
| `ESL_IMAGE_FORMAT` | `jpeg` | `jpeg`, `png` or `bmp` sent in `Base64String` |
| `ESL_PORTRAIT_ROTATION` | `90` | Rotate portrait layouts into the panel's native orientation |
| `ESL_TASK_TIMES` | `5` | `Times` field of each task |
| `ESL_REQUIRE_ACK` | `true` | Wait for `/result`; `false` marks labels up to date once published |
| `ESL_ACK_TIMEOUT_SECONDS` / `ESL_MAX_ATTEMPTS` / `ESL_RETRY_DELAY_SECONDS` | `120` / `1` / `30` | How long to wait for the station's result; how often an update is transmitted (`1` = once, no automatic re-sends, saves label battery); delay before a re-send when `ESL_MAX_ATTEMPTS` > 1 |
| `STATION_OFFLINE_AFTER_SECONDS` | `180` | Station shown offline after this long without a heartbeat |
| `MEDIA_DIR` | `media` | Where product images are stored (`/data/media` in Docker) |
| `FONT_REGULAR` / `FONT_BOLD` | DejaVu / Arial | TrueType fonts used for rendering |
