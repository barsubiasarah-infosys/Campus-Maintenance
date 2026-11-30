# Campus Facility Maintenance and Service Request Management System

Our system provides a web dashboard for maintenance administrators and an Android mobile application for campus requesters and field technicians to report, assign, track, and resolve facility maintenance concerns.

## Prerequisites

- Python 3.12+
- PostgreSQL 16+ (with a database named `campusfix` and a user with `CREATEDB` privilege for running tests)
- Git

## Backend Setup

1. Create and activate the Python 3.12 virtual environment inside `backend/`:

   ```powershell
   cd backend
   python -m venv .venv
   .\.venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   ```

2. Create `backend/.env` from `backend/.env.example` and fill in your local PostgreSQL password and demo account password (`DEMO_PASSWORD`, minimum 8 characters):

   ```powershell
   Copy-Item .env.example .env
   ```

3. Run database migrations, create the database cache table, and seed demo data:

   ```powershell
   python manage.py migrate
   python manage.py createcachetable
   python manage.py seed_demo
   ```

   To reset and re-seed the 25 deterministic demo requests, attachments, work logs, status history, and notifications:

   ```powershell
   python manage.py seed_demo --reset
   ```

4. Run the test suite against PostgreSQL:

   ```powershell
   python manage.py test --settings=config.settings.test
   ```

5. Start the development server:

   ```powershell
   python manage.py runserver
   ```

   Then open the web dashboard at `http://127.0.0.1:8000/` (unauthenticated visitors are redirected to `http://127.0.0.1:8000/login/`).

## Web & API URLs

- **Admin Web Dashboard:** `http://127.0.0.1:8000/` (requires an administrator session; unauthenticated requests redirect to `/login/?next=/`)
- **Admin Web Sign-In:** `http://127.0.0.1:8000/login/` (session auth, 8-hour lifetime, cache-backed brute-force lockout via `cache_table`; sign-out is `POST /logout/`)
- **Django Admin:** `http://127.0.0.1:8000/admin/`
- **Interactive Swagger UI:** `http://127.0.0.1:8000/api/docs/`
- **OpenAPI 3 Schema (Live):** `http://127.0.0.1:8000/api/schema/`
- **REST API Base URL:** `http://127.0.0.1:8000/api/v1/`
- **Health Check (Unauthenticated):** `http://127.0.0.1:8000/health/`

### REST API Notes

- **Exported Schema & Postman Files:** See [docs/api/README.md](docs/api/README.md) for [openapi.yaml](docs/api/openapi.yaml), [campusfix.postman_collection.json](docs/api/campusfix.postman_collection.json), and [campusfix.postman_environment.json](docs/api/campusfix.postman_environment.json).
- **Authentication Header:**
  ```http
  Authorization: Token <key>
  ```
  Obtain a token via `POST /api/v1/auth/login/` with `{"email": "...", "password": "..."}`. Each token is valid for 7 days from creation, and logging in issues a fresh token (one active mobile session per user).

## Environment Variables (`backend/.env`)

| Variable | Default (`dev`) | Purpose |
|---|---|---|
| `DJANGO_SETTINGS_MODULE` | `config.settings.dev` | Settings module (`config.settings.dev`, `config.settings.prod`, or `config.settings.test`) |
| `SECRET_KEY` | dev placeholder | Django secret key (required and validated in `prod.py`) |
| `DEBUG` | `True` in `dev`, forced `False` in `prod` | Debug mode toggle |
| `ALLOWED_HOSTS` | `localhost,127.0.0.1,10.0.2.2` | Comma-separated allowed hostnames (required in `prod.py`) |
| `CSRF_TRUSTED_ORIGINS` | *(empty)* | Comma-separated origins for CSRF verification in production |
| `DB_NAME` | `campusfix` | PostgreSQL database name |
| `DB_USER` | `campusfix` | PostgreSQL database user |
| `DB_PASSWORD` | *(empty)* | PostgreSQL password |
| `DB_HOST` | `localhost` | PostgreSQL host |
| `DB_PORT` | `5432` | PostgreSQL port |
| `DEMO_PASSWORD` | *(empty)* | Password assigned to demo accounts by `python manage.py seed_demo` |
| `SECURE_SSL_REDIRECT` | `True` in `prod` | Redirect HTTP to HTTPS in production (`/health/` is always exempt) |
| `SECURE_HSTS_SECONDS` | `31536000` in `prod` | HTTP Strict Transport Security max-age in seconds |
| `SECURE_HSTS_INCLUDE_SUBDOMAINS` | `True` in `prod` | Include subdomains in HSTS header |
| `SECURE_HSTS_PRELOAD` | `True` in `prod` | Enable HSTS preload flag |
| `MEDIA_STORAGE_BACKEND` | `local` | Media storage backend in `prod.py`: `local` (`FileSystemStorage`) or `s3` (`django-storages` S3) |
| `AWS_STORAGE_BUCKET_NAME` | *(empty)* | S3 bucket name (required when `MEDIA_STORAGE_BACKEND=s3`) |
| `AWS_ACCESS_KEY_ID` | *(empty)* | S3 access key ID |
| `AWS_SECRET_ACCESS_KEY` | *(empty)* | S3 secret access key |
| `AWS_S3_REGION_NAME` | *(empty)* | S3 region name |
| `AWS_S3_ENDPOINT_URL` | *(empty)* | Custom S3-compatible endpoint URL (e.g., Cloudflare R2, MinIO, DigitalOcean Spaces) |
| `AWS_S3_CUSTOM_DOMAIN` | *(empty)* | Optional CDN or custom domain for media URLs |
| `AWS_QUERYSTRING_AUTH` | `False` | `False` = clean public object URLs; `True` = time-limited presigned URLs (see trade-off below) |

### Media Storage Trade-Off: Public vs. Signed S3 URLs (`AWS_QUERYSTRING_AUTH`)

In production (`config.settings.prod`), setting `MEDIA_STORAGE_BACKEND=s3` stores uploaded evidence and before/after maintenance photos in an S3-compatible bucket:
- **`AWS_QUERYSTRING_AUTH=False` (default):** Generates stable, cache-friendly URLs without query-string signatures. This works well with `cached_network_image` in the Flutter app and browser caching on the web dashboard when the bucket prefix allows read access via a CDN or bucket policy.
- **`AWS_QUERYSTRING_AUTH=True`:** Generates time-limited presigned URLs so the bucket can stay completely private. Because the signature query parameters change on each serialization, client-side image caches expire with the signature and require fresh API fetches after the presigned URL expires.

## Deployment (Render + S3 Media Storage)

Production deployment configuration lives in [render.yaml](render.yaml) (Render Web Service + Managed PostgreSQL) using `config.settings.prod`, Gunicorn, WhiteNoise static assets, and `django-storages` S3-compatible media storage (`MEDIA_STORAGE_BACKEND=s3`).

For full step-by-step setup from a blank account, environment variable descriptions, object storage URL configuration, demo data seeding, smoke tests, and demo-day checks, see [docs/deployment-guide.md](docs/deployment-guide.md).

## Demo Accounts

All seeded demo accounts use the password configured in `DEMO_PASSWORD` inside `backend/.env`:

| Role | Email | Notes |
|------|-------|-------|
| Administrator | `admin@campusfix.test` | Sign in at `/login/` for the web dashboard (`/`) and at `/admin/` for Django admin |
| Technician | `tech1@campusfix.test` | Electrical and Plumbing Unit |
| Technician | `tech2@campusfix.test` | Carpentry and IT Support Unit |
| Requester | `requester1@campusfix.test` | College of Science |
| Requester | `requester2@campusfix.test` | College of Engineering |
| Requester | `requester3@campusfix.test` | University Library |

### Role and Django Admin Synchronization

Users authenticate with their email address (case-insensitive). Every account with `role=admin` automatically receives `is_staff=True` and `is_superuser=True` on save and can sign in to `/admin/`. Accounts with `role=requester` or `role=technician` always have `is_staff=False` and `is_superuser=False`. Running `python manage.py createsuperuser` also assigns `role=admin`.
