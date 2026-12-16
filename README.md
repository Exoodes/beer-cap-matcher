# Beer Cap Matcher

[![CI](https://github.com/Exoodes/beer-cap-matcher/actions/workflows/ci.yml/badge.svg)](https://github.com/Exoodes/beer-cap-matcher/actions/workflows/ci.yml)

This project provides a FastAPI service for matching beer caps using image embeddings and FAISS.

## Running with Docker Compose

Build and start the services:

```bash
docker compose up --build
```

The API will be available at `http://localhost:8000`.

### Health Checks

- `/health` checks that PostgreSQL and MinIO are reachable and returns `503` if
  either is down. It also reports whether image matching is enabled.
- `docker-compose.yml` defines health checks for the API, PostgreSQL and MinIO services.

Use `docker compose ps` to view container health states.

## Live

Runs on delphi (setup notes: the `home-server` repo) as compose project `beercaps`, from
`/srv/beer-caps`: this repo in `api/`, beer-cap-frontend in `web/`, secrets in
`.env` (`deploy/.env.example`). A Cloudflare Tunnel serves
`api.`, `caps.` and `files.jakubmaca.com`; no ports are published.

Merge to `master`, then on delphi:

```bash
/srv/beer-caps/api/deploy/deploy.sh
```

It pulls both repos, builds, migrates and waits until everything is healthy.
**Never `down -v`** on project `beercaps`: that deletes the caps and photos.
Backups are home-server's nightly job.

A new, empty database is seeded with the first 103 caps once. The script can't
resume: if it stops halfway, start again with an empty database and bucket.

```bash
cd /srv/beer-caps/api
docker compose -p beercaps -f deploy/compose.yaml --env-file ../.env run --rm \
  -v "$PWD/data/images:/app/data/images:ro" api python -m scripts.seed_db
```

## Database Migrations

The schema is managed with [Alembic](https://alembic.sqlalchemy.org/)
(`migrations/`). `python -m scripts.create_tables` (run by `make setup-postgres`
and on every container start) applies all pending migrations. Databases created
before migrations existed are detected and stamped at the baseline first.

After changing an entity in `src/db/entities`, generate a migration and review it:

```bash
alembic revision --autogenerate -m "describe the change"
alembic upgrade head
```

`tests/test_migrations.py` fails if the migrations and the models drift apart.

## Uploads

Cap photos are validated and normalized on upload: anything Pillow cannot
decode is rejected with `415`, files over `MAX_UPLOAD_BYTES` (20 MB) with `413`.
Images are rotated according to their EXIF orientation, downscaled to
`MAX_IMAGE_SIDE` (2048 px) and stored as JPEG under a generated key
(`caps/<uuid>.jpg`), never under the client's filename.

## Stats

`GET /stats/` (public, like the other reads) returns counts over the whole
collection for the home dashboard: caps, and the beers, brands and countries
that have caps; caps collected this month and a running total per month (by
`collected_date`, in Prague time); the 5 caps entered last; every cap's ID.
A cap created without `collected_date` is dated today.

## Image Matching

Image matching (CLIP embeddings + FAISS) is **off by default**, because the
models need about 1.5 GB of RAM. Without it the API still serves the whole
collection; the `/similarity` and augmentation endpoints return `503`.
Set `ENABLE_MATCHING=true` to turn it on. CLIP weights are then downloaded to
the same directory as the U²-Net model on first start.

## U²-Net Model

The application uses the [U²-Net](https://github.com/xuebinqin/U-2-Net) model for
background removal. By default the model weights are expected at
`models/u2net.pth`. You can download the weights with:

```bash
python -m scripts.download_u2net
```

To store the model in a different location, set the `U2NET_MODEL_PATH`
environment variable to your desired path before running the download script or
the application.

## Creating Beer Caps

The API uses `BeerCapCreateSchema` when creating new caps.
Examples of request payloads:

Creating a cap for an existing beer:

```json
{
  "filename": "cap.jpg",
  "variant_name": "special",
  "collected_date": "2024-05-01",
  "beer_id": 1
}
```

Creating a cap and a new beer in one request:

```json
{
  "filename": "new_cap.jpg",
  "beer_name": "New Lager",
  "beer_brand_name": "Acme Brewery",
  "country_name": "Germany"
}
```

Provide `beer_id` to attach the cap to an existing beer, or `beer_name` with optional brand and country information to create a new beer.

## Creating Beer and Cap Entries

The `BeerCapFacade` no longer includes the `create_beer_with_cap_and_upload`
shortcut. To add beer and cap records:

- Use `BeerCapFacade.create_cap_and_related_entities` to create a new beer and
  its cap in a single call.
- For an existing beer, first create the beer via `create_beer` from
  `src.db.crud.beer_crud` and then call
  `BeerCapFacade.create_cap_for_existing_beer_and_upload`.

Both flows upload cap images to MinIO and return the created database entries.



---

## Local Development Setup

To ensure your local environment matches our CI pipeline, you must use a virtual environment, set up pre-commit hooks, and configure your editor.

### Prerequisites
* **Python 3.12+** installed on your system. You can verify your installation by running `python --version` in your terminal.

### 1. Virtual Environment
Create and activate a virtual environment (named `.venv`) to isolate dependencies:
* **Create:** `python -m venv .venv`
* **Activate (Mac/Linux):** `source .venv/bin/activate`
* **Activate (Windows):** `.\.venv\Scripts\activate`

### 2. Install Dependencies & Pre-commit Hooks
We use `pre-commit` to automatically format code (via Black) and check for common issues before every commit.
1. With your virtual environment activated, install dependencies:
   `pip install -r requirements.txt`
2. Install the git hooks:
   `pre-commit install`

Once installed, the hooks will run automatically on `git commit`.

### 3. VS Code Configuration
To format your code automatically on save, install the **Black Formatter** extension (by Microsoft) and ensure your `.vscode/settings.json` includes:

{
  "[python]": {
    "editor.defaultFormatter": "ms-python.black-formatter",
    "editor.formatOnSave": true
  }
}
