# CampusFix — Campus Facility Maintenance & Service Request Management System

**CampusFix** is a full-stack campus facility maintenance platform built for the University of Southern Mindanao (USM). It combines a **Django 5 + Django REST Framework** backend, a server-rendered **Administrative Web Dashboard**, and a **Flutter Android application (`edu.usm.campusfix`)** for campus requesters and field technicians to report, dispatch, track, discuss, resolve, and rate maintenance requests end-to-end.

---

## Live Production Deployment (Render + PostgreSQL + Backblaze B2)

| Service / Endpoint | Live URL |
|---|---|
| **Admin Web Dashboard** | `https://campusfix-api-bjjo.onrender.com/` |
| **System Health Check** | `https://campusfix-api-bjjo.onrender.com/health/` |
| **Interactive Swagger API Docs** | `https://campusfix-api-bjjo.onrender.com/api/docs/` |
| **OpenAPI 3.0 Schema** | `https://campusfix-api-bjjo.onrender.com/api/schema/` |
| **REST API Base URL (HTTPS)** | `https://campusfix-api-bjjo.onrender.com/api/v1/` |

> **Render Free-Tier Cold Start:** When the service has been idle for 15+ minutes, the **first** browser visit or mobile API call may take **~30–45 seconds** while the container wakes up. Visit `/health/` until `{"status": "ok", "database": "ok"}` responds; all subsequent requests execute in under a second.

---

## Android Release APK (`v1.0.0`) — Download & Installation

The signed universal Android release APK is published on GitHub Releases and pre-configured to connect over HTTPS to `https://campusfix-api-bjjo.onrender.com/api/v1`:

- **Direct APK Download**: https://github.com/barsubiasarah-infosys/Campus-Maintenance/releases/download/v1.0.0/CampusFix-release.apk
- **GitHub Release Page**: https://github.com/barsubiasarah-infosys/Campus-Maintenance/releases/tag/v1.0.0

| Field | Value |
|---|---|
| **Filename** | `CampusFix-release.apk` |
| **Application ID** | `edu.usm.campusfix` |
| **Version** | `1.0.0` (`versionCode: 1`) |
| **Architectures** | Universal (`arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| **File Size** | `53.94 MB` (`56,564,965` bytes) |
| **SHA-256 Checksum** | `E980E4ED525685B45417C3BF2AEF5DC87072EDC1183B97BCAA8F3C0D9B702B38` |
| **Media Storage** | Backblaze B2 (S3-compatible via `django-storages`) |

### Installing on an Android Device
1. Open the direct `.apk` download link above on your Android phone (or transfer `CampusFix-release.apk` via USB / Google Drive).
2. Tap the downloaded `CampusFix-release.apk` file in your notifications or **Files** app.
3. If prompted to allow unknown sources, tap **Settings**, enable **Allow from this source**, and return to the installer.
4. Tap **Install**, then tap **Open** to launch **CampusFix**.

---

## Role-Based Usage Guide

CampusFix enforces strict **Role-Based Access Control (RBAC)**:
- **Administrators** operate exclusively on the **Django Web Dashboard** (`/`).
- **Requesters** (students, faculty, staff) and **Technicians** operate on the **Flutter Android App** (`edu.usm.campusfix`).

### 1. Requester Workflow (Flutter Android App)
- **Sign In / Sign Up**: Authenticate with a seeded requester account or register a new requester account directly in-app.
- **Submit & Manage Requests**: Tap **New request**, pick Category, Building, Room, and Priority, attach up to 5 **Evidence** photos, and submit (`MR-2026-XXXX`). Edit details, add/delete evidence photos, or **Cancel** with a reason while `submitted` / `under_review`.
- **Search, Filter & Sort**: Use the 350ms debounced search bar (`?search=`), status filter chips, and the **Filter & Sort** bottom sheet (Priority, Category, Building, Overdue SLA only, and Sort by Newest / Oldest / Highest priority / SLA due soonest).
- **Discussion & Alerts**: Post/edit/delete comments on active tickets and monitor unread workflow notifications on the **Alerts** tab (with swipe-to-delete and Clear Read).
- **Close & Rate or Reopen**: When a technician marks a job `completed`, inspect the **After** photo and either tap **Acknowledge completion** (with an optional 1–5 star rating and feedback) or **Dispute / Reopen** with a reason.

### 2. Administrator Workflow (Django Web Dashboard)
- **Dashboard (`/`)**: View real-time KPIs (**Pending**, **In progress**, **Overdue SLA**, **Completed in period**, **Average turnaround**), daily volume and category charts, technician workload, and highlighted overdue items in the unresolved queue.
- **Triage & Dispatch (`/requests/`)**: Filter by status tabs, search, priority, category, building, technician, date range, or **Overdue only**; export filtered tickets to CSV (including `sla_due_at` and `sla_state`). On any request detail page: **Start review**, **Assign** / **Reassign** technician, **Set priority** (automatically recalculates `sla_due_at`), **Reject** with reason, **Close**, moderate attachments/work logs, and reply in **Discussion**.
- **Reports & Technicians (`/reports/`, `/technicians/`)**: Track **SLA Compliance %** broken down by priority (`urgent=4h`, `high=24h`, `medium=72h`, `low=168h`), **Average Satisfaction Rating**, per-technician turnaround & rating averages, and full CSV report exports.
- **Master Data & Users (`/master-data/`, `/users/`)**: Manage campus Buildings, Rooms, Categories, and User accounts (create with password confirmation, edit roles with last-admin protection, deactivate/reactivate, and reset temporary passwords).

### 3. Technician Workflow (Flutter Android App)
- **My Jobs (`Assigned` / `In progress` / `Done`)**: View assigned tickets with requester details, relative age, Category chip, and SLA pill; filter/search across jobs.
- **Execute & Document Repairs**: Tap **Start work** to transition to `in_progress`, record/edit/delete **Work logs**, upload **Before** and **After** photos, coordinate in **Discussion**, and submit **Complete job** (server-enforced requirement of completion notes and at least one **After** photo).

### 5-Minute End-to-End Evaluation Walkthrough
1. **Requester (Android)**: Sign in as `requester1@campusfix.test` → submit a new **High** priority request with an **Evidence** photo → verify `MR-2026-XXXX` appears with `Submitted` and `On track` SLA pills.
2. **Admin (Web)**: Sign in at `https://campusfix-api-bjjo.onrender.com/` as `admin@campusfix.test` → open the ticket from the top-bar **Notification Bell** → verify the Backblaze B2 Evidence photo → click **Start review** → **Assign technician** (`Marco Santos`).
3. **Technician (Android)**: Sign in as `tech1@campusfix.test` → open the job under **Assigned** → tap **Start work** → add a **Work log**, post a **Discussion** reply, upload **Before** & **After** photos → tap **Complete job**.
4. **Requester (Android)**: Sign back in as `requester1@campusfix.test` → open the alert → tap **Acknowledge completion** → select **5 stars** + feedback → confirm (`Closed`, `SLA met`, read-only **Satisfaction rating** card).
5. **Admin (Web)**: Refresh the ticket, **Dashboard** (`/`), and **Reports** (`/reports/`) to confirm the append-only **Status timeline**, **5 / 5** rating, updated SLA compliance %, and **Export CSV**.

---

## Seeded Dataset & Demo Accounts

Running `python manage.py seed_rich_demo` (idempotent & non-destructive; pass `--force` in production) populates a realistic USM campus dataset across PostgreSQL:

| PostgreSQL Table | Records | Highlights |
|---|---:|---|
| `accounts_user` | **23** | 2 Administrators, 6 Technicians (Electrical/Plumbing, Carpentry/IT, HVAC, Civil, Network), 15 Requesters |
| `facilities_building` | **12** | ADM, SCI, ENG, LIB, CEIT, CAS, CBDEM, GYM, SCILAB, STUCEN, ENGANX, DORM |
| `facilities_room` | **50** | 4–5 rooms per campus building |
| `facilities_category` | **11** | All 7 core categories plus 4 specialized campus trade categories |
| `maintenance_servicerequest` | **114** | All 8 statuses (`submitted`, `under_review`, `assigned`, `in_progress`, `completed`, `closed`, `cancelled`, `rejected`) & 4 priorities; includes overdue open tickets, 2 reassigned tickets, 1 reopened ticket, 2 cancelled, 2 rejected, and 11 rated closed tickets |
| `maintenance_requestattachment` | **186** | 50 `evidence`, 75 `before`, 61 `after` photos |
| `maintenance_worklog` | **134** | Technician progress logs |
| `maintenance_requestcomment` | **22** | Multi-turn requester/technician/admin discussion threads |
| `maintenance_statushistory` | **495** | Append-only audit trail entries |
| `notifications_notification` | **648** | Cross-role workflow & comment alerts |

### Demo Accounts
All seeded accounts use the password configured in `DEMO_PASSWORD` (stored only in environment variables—never committed to Git):

| Role | Portal / Client | Email | Unit / Department |
|---|---|---|---|
| **Administrator** | Web Dashboard & `/admin/` | `admin@campusfix.test` | Facilities Management Office |
| **Administrator** | Web Dashboard & `/admin/` | `admin2@campusfix.test` | Physical Plant & Facilities Office |
| **Technician** | Flutter Android App | `tech1@campusfix.test` | Electrical and Plumbing Unit |
| **Technician** | Flutter Android App | `tech2@campusfix.test` | Carpentry and IT Support Unit |
| **Requester** | Flutter Android App | `requester1@campusfix.test` | College of Science |
| **Requester** | Flutter Android App | `requester2@campusfix.test` | College of Engineering |
| **Requester** | Flutter Android App | `requester3@campusfix.test` | University Library |

> Every user with `role=admin` automatically synchronizes `is_staff=True` and `is_superuser=True`; `requester` and `technician` accounts always enforce `is_staff=False` and `is_superuser=False`.

---

## Repository Structure

```text
campus-maintenance/
├── render.yaml                      # Render Web Service + Managed PostgreSQL blueprint
├── README.md                        # Project overview, live deployment & setup guide
├── docs/
│   ├── deployment-guide.md          # Production deployment runbook (Render + S3/B2)
│   └── api/
│       ├── openapi.yaml             # Exported OpenAPI 3.0 schema (drf-spectacular)
│       └── campusfix.postman_*.json # Postman collection & environment
├── backend/                         # Django 5 + DRF API & Admin Web Dashboard
│   ├── manage.py
│   ├── config/                      # Settings (base/dev/prod/test), URL routing, API errors
│   ├── accounts/                    # Custom User model, ExpiringToken auth (7-day TTL), RBAC
│   ├── facilities/                  # Buildings, Rooms, Categories master data
│   ├── maintenance/                 # ServiceRequest, SLA, Attachments, WorkLogs, Comments, History
│   │   └── management/commands/     # seed_demo.py, seed_defense_data.py, seed_rich_demo.py
│   ├── notifications/               # In-app notifications & unread badge counts
│   ├── reports/                     # Turnaround, SLA compliance, workload & rating analytics
│   ├── dashboard/                   # Server-rendered Admin Web views, forms & CSV exports
│   ├── templates/                   # Tailwind CSS + Lucide + Chart.js templates
│   └── static/                      # Design tokens CSS & chart scripts
└── mobile/                          # Flutter Android Client (edu.usm.campusfix)
    ├── pubspec.yaml                 # Riverpod, Dio, GoRouter, cached_network_image, image_picker
    ├── android/                     # Gradle & release signing configuration
    ├── lib/
    │   ├── core/                    # AppConfig, ApiClient, AuthInterceptor, GoRouter, shared widgets
    │   └── features/                # auth, requests, technician, notifications, profile
    └── test/                        # 280 automated unit, widget & responsive viewport tests
```

---

## Local Development Setup

### Prerequisites
- Python 3.12+ & PostgreSQL 16+ (database `campusfix`, user with `CREATEDB` for tests)
- Flutter SDK (Channel stable) & JDK 21 (required by Android Gradle Plugin `9.3.1`)
- Git

### 1. Backend Setup (`backend/`)
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env   # Fill in DB_PASSWORD and DEMO_PASSWORD
python manage.py migrate
python manage.py createcachetable
python manage.py seed_rich_demo
python manage.py runserver
```
Open `http://127.0.0.1:8000/` for the Web Dashboard or `http://127.0.0.1:8000/api/docs/` for Swagger UI.

### 2. Flutter Mobile Setup (`mobile/`)
```powershell
cd mobile
flutter pub get
flutter run                                # Debug mode defaults to http://localhost:8000/api/v1
flutter build apk --release                # Release mode defaults to https://campusfix-api-bjjo.onrender.com/api/v1
```

### 3. Automated Verification Suites
- **Backend (159 PostgreSQL tests)**:
  ```powershell
  cd backend
  python manage.py check
  python manage.py makemigrations --check --dry-run
  python manage.py test --settings=config.settings.test
  ```
- **Mobile (280 Flutter tests & static analysis)**:
  ```powershell
  cd mobile
  flutter analyze --no-pub
  flutter test --no-pub
  ```

---

## Environment Variables (`backend/.env` / Render)

| Variable | Default (`dev`) | Purpose |
|---|---|---|
| `DJANGO_SETTINGS_MODULE` | `config.settings.dev` | `config.settings.dev`, `config.settings.prod`, or `config.settings.test` |
| `SECRET_KEY` | dev placeholder | Django secret key (validated in `prod.py`) |
| `DEBUG` | `True` (`False` in `prod`) | Debug mode toggle |
| `ALLOWED_HOSTS` | `localhost,127.0.0.1,10.0.2.2` | Comma-separated allowed hostnames |
| `CSRF_TRUSTED_ORIGINS` | *(empty)* | Comma-separated trusted HTTPS origins |
| `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT` | `campusfix` / `localhost:5432` | PostgreSQL connection parameters |
| `DEMO_PASSWORD` | *(empty)* | Password assigned by `seed_demo` / `seed_defense_data` / `seed_rich_demo` |
| `MEDIA_STORAGE_BACKEND` | `local` | `local` (`FileSystemStorage`) or `s3` (`django-storages` for Backblaze B2 / S3) |
| `AWS_STORAGE_BUCKET_NAME`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_S3_REGION_NAME`, `AWS_S3_ENDPOINT_URL`, `AWS_S3_CUSTOM_DOMAIN`, `AWS_QUERYSTRING_AUTH` | *(empty / `False`)* | S3-compatible media storage settings (see [docs/deployment-guide.md](docs/deployment-guide.md)) |
