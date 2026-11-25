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
| App UI | http://localhost:5173. Sign in with `admin@example.com` / `Passw0rd1` |
| Website | http://localhost:5174 |
| API docs | http://localhost:8000/docs |
| PostgreSQL | `localhost:5432`, user/password/db `epaper` |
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
- To change a port, set it in a `.env` file next to the compose file: `DEV_DB_PORT`, `DEV_MQTT_PORT`, `DEV_API_PORT`, `DEV_WEBUI_PORT` or `DEV_WEBSITE_PORT`.
- **Without hardware:** a station appears on the Base stations page once something publishes a heartbeat to `/estation/<ID>/heartbeat` on `localhost:9080`. The worker shows "Connected" there when the broker is reachable.

### Tests and checks

```bash
cd ../nexinx-api     && .venv/Scripts/python -m pytest && .venv/Scripts/ruff check .
cd ../nexinx-webui   && npx tsc -b && npm run lint && npm run build
cd ../nexinx-website && npm run build
```

The API tests use SQLite and a fake MQTT client, so they need neither Docker nor a broker.

## Production

```bash
cp .env.example .env        # set POSTGRES_PASSWORD, SECRET_KEY, FIRST_ADMIN_*, PUBLIC_URL and MQTT_* passwords
docker compose up -d --build
```

This starts:
- PostgreSQL
- Mosquitto with password auth
- the API
- the worker
- the app UI on port `HTTP_PORT` (8080)
- the website on port `WEBSITE_PORT` (8081)

Operating notes:
- **Base stations** connect on `MQTT_PUBLIC_PORT` (default 1883) with `MQTT_STATION_USERNAME` / `MQTT_STATION_PASSWORD`. The broker refuses anonymous clients. Expose MQTT only on the store network or a VPN, or put it behind TLS.
- **Your own broker:** set `MQTT_HOST`/`MQTT_PORT`/`MQTT_USERNAME`/`MQTT_PASSWORD` and start without the bundled one: `docker compose up -d --build db api worker web website`.
- **Worker:** run **exactly one** `worker` replica, because it owns the MQTT client ID. The API can scale out.
- **Migrations** run when the API container starts. The worker starts once the API is healthy.
- **HTTPS:** serve the UI over HTTPS, with a TLS-terminating proxy in front of `web` and `website`. Camera scanning on phones also needs it. Production refuses to start without a strong `SECRET_KEY` and `COOKIE_SECURE=true`.
- **Health checks:**
  - `GET /health` and `GET /health/ready` (database) on the API
  - `GET /healthz` on both nginx containers
  - the worker writes a heartbeat to the database every 5 s, and the UI shows "ESL worker is not running" when it stops
- **Logs** are JSON, with a per-request `X-Request-ID`. Docker keeps at most 5 × 20 MB per container.
- **Backups:** back up the `pgdata` volume (database) **and** the `media` volume (product images; the database stores only their paths).

## How it works

```
 Browser / phone ──HTTPS──▶ nginx ──▶ FastAPI (api) ──▶ PostgreSQL ◀── ESL worker ──MQTT──▶ Mosquitto ◀──MQTT── eStation ))) labels
   scan, edit prices                    queues "push jobs"                renders PNG/JPEG,            {prefix}/{station}/taskESL
                                                                          publishes, matches results  {prefix}/{station}/result|heartbeat|message
```

1. A user assigns a product to a label, by scanning or in the UI. The API stores the binding and queues a **push job**.
2. The **worker** (`python -m app.worker`, exactly one instance) renders the label's template with the product data. It uses only the inks the panel supports (black/white plus red or yellow), then encodes and publishes the image.
3. The eStation sends the image to the label by radio and reports back on `/result`. The worker matches the result by Token or TagID and marks the label **Up to date** or **Failed**. Labels with no result are retried, then marked failed.
4. When product data changes (in the UI, by CSV import or by a scheduled change), every label showing the product is re-sent. Saving a template does the same.

### MQTT protocol (vendor sample: `nexinx-api/exmple-connection/mqtt-publish.py`)

| Direction | Topic | Payload |
|---|---|---|
| platform → station | `/estation/{stationId}/taskESL` | msgpack `[[TagID, Pattern, PageIndex, R, G, B, Times, Token, OldKey, NewKey, Base64Image]]` |
| station → platform | `/estation/{stationId}/result` | msgpack, matched back by `Token` / `TagID` |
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
| `ESL_ACK_TIMEOUT_SECONDS` / `ESL_MAX_ATTEMPTS` / `ESL_RETRY_DELAY_SECONDS` | `120` / `3` / `30` | Retry policy |
| `STATION_OFFLINE_AFTER_SECONDS` | `180` | Station shown offline after this long without a heartbeat |
| `MEDIA_DIR` | `media` | Where product images are stored (`/data/media` in Docker) |
| `FONT_REGULAR` / `FONT_BOLD` | DejaVu / Arial | TrueType fonts used for rendering |
