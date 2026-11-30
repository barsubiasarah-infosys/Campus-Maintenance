# CampusFix Production Deployment Guide (Render + Object Storage)

This guide explains how our team deploys the CampusFix Django/DRF backend, PostgreSQL database, and S3-compatible media storage on Render from a blank account, verify photo URLs across Flutter and the admin web dashboard, seed demo data safely, and prepare for defense day.

---

## 1. Deployment Architecture

Render deploys two managed resources declared in [render.yaml](../render.yaml):

1. **Web Service (`campusfix-api`):** Python `3.12.7` service running out of `backend/`, built with `pip install -r requirements.txt` and `collectstatic`, and started with:
   ```text
   python manage.py migrate --noinput && python manage.py createcachetable && gunicorn config.wsgi:application
   ```
   - Static CSS, JS, and vendor assets are compressed and served by WhiteNoise (`CompressedManifestStaticFilesStorage`).
   - Render checks service liveness at `/health/` (exempt from `SECURE_SSL_REDIRECT` in `backend/config/settings/prod.py`), returning `200 {"status": "ok", "database": "ok"}`.
2. **PostgreSQL Database (`campusfix-db`):** Managed PostgreSQL database automatically injected into `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `DB_HOST`, and `DB_PORT` via Render's `fromDatabase` binding.
3. **S3-Compatible Object Storage (Cloudflare R2, AWS S3, or equivalent):** Persistent external storage (`MEDIA_STORAGE_BACKEND=s3`) for uploaded evidence, before-repair, and after-repair photos. Render web instances use an ephemeral local disk, so object storage is required to keep uploaded photos across restarts and redeploys.

---

## 2. Production Environment Variables

Configure these variables on the Render Web Service (most are pre-declared in [render.yaml](../render.yaml)):

| Variable | Render Source / Example | Required | Purpose |
|---|---|---|---|
| `DJANGO_SETTINGS_MODULE` | `config.settings.prod` | Yes | Activates production security settings, WhiteNoise static files, and configurable media storage |
| `PYTHON_VERSION` | `3.12.7` | Recommended | Matches our tested local runtime (`3.12.7`) |
| `SECRET_KEY` | Auto-generated (`generateValue: true`) | Yes | Cryptographic signing key; use at least 50 random characters to satisfy Django's deploy check (`security.W009`) |
| `ALLOWED_HOSTS` | `campusfix-api.onrender.com` | Yes | Comma-separated hostnames accepted by Django (no `https://` scheme or trailing slash) |
| `CSRF_TRUSTED_ORIGINS` | `https://campusfix-api.onrender.com` | Yes | Comma-separated HTTPS origins required for admin web dashboard form logins and POST actions |
| `DB_NAME` | `fromDatabase` (`campusfix-db`) | Yes | PostgreSQL database name |
| `DB_USER` | `fromDatabase` (`campusfix-db`) | Yes | PostgreSQL username |
| `DB_PASSWORD` | `fromDatabase` (`campusfix-db`) | Yes | PostgreSQL password |
| `DB_HOST` | `fromDatabase` (`campusfix-db`) | Yes | PostgreSQL internal hostname |
| `DB_PORT` | `fromDatabase` (`campusfix-db`) | Yes | PostgreSQL port (`5432`) |
| `MEDIA_STORAGE_BACKEND` | `s3` | Yes | Selects `storages.backends.s3.S3Storage` instead of ephemeral local disk (`FileSystemStorage`) |
| `AWS_STORAGE_BUCKET_NAME` | `campusfix-media` | Yes (`s3`) | Object storage bucket name |
| `AWS_ACCESS_KEY_ID` | Bucket API key ID | Yes (`s3`) | S3-compatible access key with read/write object permissions |
| `AWS_SECRET_ACCESS_KEY` | Bucket API secret key | Yes (`s3`) | S3-compatible secret access key |
| `AWS_S3_REGION_NAME` | `auto` (R2) or `us-west-004` (B2) / `ap-southeast-1` (AWS) | Bucket-dependent | Region passed to `boto3` (`auto` for Cloudflare R2; bucket region such as `us-west-004` for Backblaze B2) |
| `AWS_S3_ENDPOINT_URL` | `https://s3.<region>.backblazeb2.com` or `https://<account-id>.r2.cloudflarestorage.com` | Non-AWS S3 | Custom S3 API endpoint (required for Backblaze B2, Cloudflare R2, DigitalOcean Spaces, MinIO; leave blank for AWS S3) |
| `AWS_S3_CUSTOM_DOMAIN` | `pub-<hash>.r2.dev` or CDN hostname | Conditional | Overrides generated public file URLs (no `https://`); essential for Cloudflare R2 when using `AWS_QUERYSTRING_AUTH=False` |
| `AWS_QUERYSTRING_AUTH` | `False` or `True` | Yes | Controls whether attachment URLs are unsigned public URLs or time-limited presigned URLs (see Section 3) |
| `DEMO_PASSWORD` | Strong 12+ character password | Seed only | Password assigned to demo accounts created by `manage.py seed_demo` |
| `WEB_CONCURRENCY` | `2` | Optional | Number of Gunicorn worker processes |

---

## 3. Photo Storage Verification & Public vs. Signed URLs (`AWS_QUERYSTRING_AUTH`)

Our backend and mobile client handle media URLs consistently across local storage and S3:

- **API serialization:** `RequestAttachmentSerializer.get_file_url` (`backend/maintenance/serializers.py`) reads `obj.file.url` and passes it through `request.build_absolute_uri(url)`. When `MEDIA_STORAGE_BACKEND=s3`, `S3Storage` returns an `https://` URL, which `build_absolute_uri` preserves verbatim.
- **Web dashboard:** `backend/templates/partials/photo_gallery.html` renders `<img src="{{ item.file.url }}">` and lightbox `data-gallery-src="{{ item.file.url }}"`. No restrictive `Content-Security-Policy` blocks external bucket URLs.
- **Flutter mobile app:** `RequestPhotoGallery` (`mobile/lib/core/widgets/request_photo_gallery.dart`) passes attachment `fileUrl` through `resolveGalleryImageUrl`, which preserves absolute `https://` URLs unchanged into `CachedNetworkImage`.

### Choosing `AWS_QUERYSTRING_AUTH=False` vs. `True`

| Option | Behavior | When to Use | Important Caveat |
|---|---|---|---|
| **`AWS_QUERYSTRING_AUTH=False`** *(Blueprint default)* | Returns stable unsigned URLs (`https://<domain>/<key>`). Friendly to browser cache and Flutter `CachedNetworkImage`. | Publicly readable bucket prefix or CDN / Cloudflare R2 `r2.dev` public URL. | On Cloudflare R2, the raw API endpoint (`*.r2.cloudflarestorage.com`) rejects anonymous GET requests. Set **`AWS_S3_CUSTOM_DOMAIN`** to your bucket's public `pub-*.r2.dev` or custom CDN domain so photos load in both Flutter and the web dashboard. |
| **`AWS_QUERYSTRING_AUTH=True`** | Keeps the bucket **100% private** and generates 1-hour AWS4-HMAC-SHA256 signed URLs (`?X-Amz-Algorithm=...`). | Strict privacy requirement where bucket public access stays disabled (`AWS_S3_CUSTOM_DOMAIN` left blank). | Signature query strings change on every API response, so `CachedNetworkImage` treats refreshed URLs as new cache keys and expired URLs require re-fetching request details. Set `AWS_S3_ENDPOINT_URL` accurately and `AWS_S3_REGION_NAME=auto` (for R2) or your AWS region. |

---

## 4. Step-by-Step Deployment From a Blank Account

### Step 1: Create an S3-Compatible Media Bucket (Cloudflare R2 Example)

1. Sign up for Cloudflare (free R2 tier gives 10 GB/month storage with zero egress fees) and open **R2 Object Storage**.
2. Create a bucket (for example, `campusfix-media`).
3. Create an **R2 API Token** with **Object Read & Write** permission scoped to `campusfix-media`. Record:
   - Access Key ID (`AWS_ACCESS_KEY_ID`)
   - Secret Access Key (`AWS_SECRET_ACCESS_KEY`)
   - S3 API endpoint URL (`https://<account-id>.r2.cloudflarestorage.com` -> `AWS_S3_ENDPOINT_URL`)
   - Region: `auto` (`AWS_S3_REGION_NAME`)
4. Decide URL access mode:
   - **Recommended for smooth caching (`AWS_QUERYSTRING_AUTH=False`):** Enable R2 **Public Development URL** (`pub-<id>.r2.dev`) or connect a custom domain, then set `AWS_S3_CUSTOM_DOMAIN` to that hostname (without `https://`).
   - **Private bucket (`AWS_QUERYSTRING_AUTH=True`):** Leave public access disabled and `AWS_S3_CUSTOM_DOMAIN` empty, and set `AWS_QUERYSTRING_AUTH=True`.

### Step 2: Deploy the Render Blueprint

1. Create a Render account and connect your GitHub repository.
2. Click **New + -> Blueprint**, select the repository, and let Render read [render.yaml](../render.yaml) from the repo root.
3. Fill in the prompted `sync: false` environment variables:
   - `ALLOWED_HOSTS`: Set temporarily to `*` or your chosen service hostname (`<service-name>.onrender.com`), then narrow it to your exact Render hostname once created (e.g., `campusfix-api.onrender.com`).
   - `CSRF_TRUSTED_ORIGINS`: `https://<service-name>.onrender.com` (exact scheme + host, no trailing slash).
   - `AWS_STORAGE_BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_S3_REGION_NAME`, `AWS_S3_ENDPOINT_URL`, `AWS_S3_CUSTOM_DOMAIN` (blank if using signed URLs).
   - `DEMO_PASSWORD`: A strong 12+ character password (see security warning below).
4. Click **Apply** and monitor the build and deploy logs:
   - Confirm `collectstatic` completes without missing static files.
   - Confirm `migrate` and `createcachetable` succeed.
   - Confirm `https://<service-name>.onrender.com/health/` returns HTTP `200` with `{"status": "ok", "database": "ok"}`.

### Step 3: Verify Deployment Configuration Locally Before Pushing

You can validate production Django settings anytime from PowerShell using dummy environment variables (without touching `backend/.env`):

```powershell
cd backend
$env:DJANGO_SETTINGS_MODULE="config.settings.prod"
$env:SECRET_KEY="replace-with-50-plus-random-characters-for-local-check"
$env:ALLOWED_HOSTS="campusfix-api.onrender.com"
$env:CSRF_TRUSTED_ORIGINS="https://campusfix-api.onrender.com"
$env:DB_NAME="campusfix"; $env:DB_USER="campusfix"; $env:DB_PASSWORD="dummy"
$env:DB_HOST="localhost"; $env:DB_PORT="5432"
$env:DEMO_PASSWORD="StrongLocalCheckPassword2026!"
$env:MEDIA_STORAGE_BACKEND="s3"
$env:AWS_STORAGE_BUCKET_NAME="campusfix-media"
$env:AWS_ACCESS_KEY_ID="dummy"; $env:AWS_SECRET_ACCESS_KEY="dummy"
$env:AWS_S3_REGION_NAME="auto"
$env:AWS_S3_ENDPOINT_URL="https://example.r2.cloudflarestorage.com"
$env:AWS_QUERYSTRING_AUTH="False"
.\.venv\Scripts\python.exe manage.py check --deploy
```

The command must print `System check identified no issues (0 silenced).`

### Step 4: Seed Demo Data (Choose One Option)

> [!IMPORTANT]
> Because `DEBUG=False` in production, `manage.py seed_demo` intentionally blocks execution unless `--force` is passed. Also ensure `DEMO_PASSWORD` is a strong, non-obvious password before seeding any publicly reachable URL.

#### Option A: Run From Your Local PowerShell Against the Remote Database (Recommended)

This works on **Render Free** (which does not include interactive SSH shell access) and avoids re-seeding on container restarts:

1. In Render Dashboard -> **`campusfix-db` -> Connections**, copy the **External Database URL** components (`Hostname`, `Port`, `Database`, `Username`, `Password`).
2. In a fresh PowerShell window, load those credentials and your bucket keys only into the active terminal session:

```powershell
cd D:\capstone-workspace\campus-maintenance\backend
$env:DJANGO_SETTINGS_MODULE="config.settings.prod"
$env:SECRET_KEY="<same-or-strong-50-char-key>"
$env:ALLOWED_HOSTS="<your-render-host>.onrender.com"
$env:DB_NAME="<render-db-name>"
$env:DB_USER="<render-db-user>"
$env:DB_PASSWORD="<render-db-password>"
$env:DB_HOST="<render-external-db-host>"
$env:DB_PORT="5432"
$env:MEDIA_STORAGE_BACKEND="s3"
$env:AWS_STORAGE_BUCKET_NAME="<bucket-name>"
$env:AWS_ACCESS_KEY_ID="<access-key-id>"
$env:AWS_SECRET_ACCESS_KEY="<secret-access-key>"
$env:AWS_S3_REGION_NAME="auto"
$env:AWS_S3_ENDPOINT_URL="<s3-endpoint-url>"
$env:AWS_S3_CUSTOM_DOMAIN="<public-domain-or-empty>"
$env:AWS_QUERYSTRING_AUTH="False"
$env:DEMO_PASSWORD="<strong-demo-password>"

.\.venv\Scripts\python.exe manage.py migrate --noinput
.\.venv\Scripts\python.exe manage.py createcachetable
.\.venv\Scripts\python.exe manage.py seed_demo --force
```

3. Close the PowerShell window immediately afterward so temporary credentials do not stay in session memory.

#### Option B: Temporary One-Time Start Command on Render

1. In Render Dashboard -> **`campusfix-api` -> Settings -> Start Command**, temporarily set:
   ```text
   python manage.py migrate --noinput && python manage.py createcachetable && python manage.py seed_demo --force && gunicorn config.wsgi:application
   ```
2. Trigger a manual deploy or save changes to run once.
3. Verify the deploy log prints `Seed complete: 6 users, 7 categories, 4 buildings, 16 rooms, 25 requests.`
4. **Immediately restore** the Start Command back to:
   ```text
   python manage.py migrate --noinput && python manage.py createcachetable && gunicorn config.wsgi:application
   ```
   and save so future restarts or deploys do not re-seed on every boot.

### Security Hygiene Before and After Defense

- Set a strong, unique **`DEMO_PASSWORD`** (minimum 12 mixed characters, never a dictionary word or shared default) whenever demo accounts exist on a public URL.
- **After your capstone defense**, sign in to `/admin/` with your own administrator account (or deactivate/delete `admin@campusfix.test`, `tech1@campusfix.test`, `tech2@campusfix.test`, and `requester1..3@campusfix.test` by unchecking **Active**) and rotate `DEMO_PASSWORD` / API secrets if the deployment remains online.

---

## 5. Post-Deployment Smoke-Test Checklist

Run these end-to-end checks against `https://<your-render-host>.onrender.com` using the admin web browser and a physical Android phone running the release APK built with `--dart-define=API_BASE_URL=https://<your-render-host>.onrender.com/api/v1`:

- [ ] **Health Check:** Open `https://<host>/health/` and confirm HTTP `200` with `{"status": "ok", "database": "ok"}`.
- [ ] **API Docs:** Open `https://<host>/api/docs/` and verify Swagger UI renders endpoints cleanly over HTTPS.
- [ ] **Web Admin & Django Admin:** Sign in at `https://<host>/login/` as an admin (`admin@campusfix.test`), verify KPI charts, request table, and CSV exports load, and confirm `https://<host>/admin/` opens cleanly with styled CSS (WhiteNoise check).
- [ ] **Requester Self-Registration (Mobile):** On the Android app, tap **Create account**, register a brand-new student/requester email, and verify automatic sign-in into **My Requests** plus account persistence across app restart.
- [ ] **Existing Account Login (Mobile):** Sign out, then sign in as `requester1@campusfix.test`.
- [ ] **Create Request & Photo Upload (Mobile):** Submit a new maintenance request with an evidence photo; confirm the uploaded image displays properly in Flutter detail view and inside the web dashboard's photo gallery.
- [ ] **Admin Triage & Assign (Web):** Open the newly submitted request in the web dashboard, mark Under Review / set priority, and assign `tech1@campusfix.test`.
- [ ] **Technician Execution (Mobile):** Sign in on mobile as `tech1@campusfix.test`, open the assigned job, tap **Start work**, add a work log, upload **Before** and **After** photos, and tap **Complete** with completion notes.
- [ ] **Requester Verification & Acknowledge (Mobile):** Sign back in as the requester (either newly signed-up user or `requester1@campusfix.test`), confirm the status shows `Completed`, confirm **Before**/**After** photos render from object storage, and tap **Acknowledge**.

---

## 6. Defense / Demo-Day Checklist

Perform these checks 15–20 minutes before your defense:

1. **Wake the Web Service (Free Tier):**
   ```powershell
   Invoke-RestMethod -Uri "https://<your-render-host>.onrender.com/health/"
   ```
   Render free web services spin down after 15 minutes of inactivity; allow ~30–60 seconds on the first wake call until `status: ok` returns.
2. **Verify Media Bucket Connectivity:** Open a seeded request with existing photos (for example, `REQ-2026-0001` or any completed request) in the admin dashboard and confirm thumbnails load cleanly from object storage without 403/404 errors.
3. **Reset Demo Data cleanly (if prior dry runs dirtied records):** Run `seed_demo --reset --force` from PowerShell using Option A in Section 4 (Wait 10 seconds, then re-verify `/health/` and a photo).
4. **Take a Database Backup (`pg_dump`):** Before presenting or making live changes, dump the Render PostgreSQL database using its External Connection URL:
   ```powershell
   pg_dump "postgresql://<db-user>:<db-password>@<external-db-host>:5432/<db-name>" -Fc -f "campusfix_pre_demo_$(Get-Date -Format yyyyMMdd_HHmm).dump"
   ```
5. **Prepare Phone + Fallback:** Charge the test Android device, connect to reliable Wi-Fi/mobile data, keep the release APK installed, and ensure admin browser tabs (`/login/` and `/`) are pre-authenticated over HTTPS.
