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

4. Run the test suite:

   ```powershell
   python manage.py test --settings=config.settings.test
   ```

5. Start the development server:

   ```powershell
   python manage.py runserver
   ```

## REST API & Documentation

- **API Base URL:** `http://127.0.0.1:8000/api/v1/`
- **Interactive Swagger UI:** `http://127.0.0.1:8000/api/docs/`
- **OpenAPI 3 Schema:** `http://127.0.0.1:8000/api/schema/`
- **Authentication Header:**
  ```http
  Authorization: Token <key>
  ```
  Obtain a token via `POST /api/v1/auth/login/` with `{"email": "...", "password": "..."}`. Each token is valid for 7 days from creation, and logging in issues a fresh token (one active mobile session per user).

## Demo Accounts

All seeded demo accounts use the password configured in `DEMO_PASSWORD` inside `backend/.env`:

| Role | Email | Notes |
|------|-------|-------|
| Administrator | `admin@campusfix.test` | Full access to web administration and Django admin (`/admin/`) |
| Technician | `tech1@campusfix.test` | Electrical and Plumbing Unit |
| Technician | `tech2@campusfix.test` | Carpentry and IT Support Unit |
| Requester | `requester1@campusfix.test` | College of Science |
| Requester | `requester2@campusfix.test` | College of Engineering |
| Requester | `requester3@campusfix.test` | University Library |

### Role and Django Admin Synchronization

Users authenticate with their email address (case-insensitive). Every account with `role=admin` automatically receives `is_staff=True` and `is_superuser=True` on save and can sign in to `/admin/`. Accounts with `role=requester` or `role=technician` always have `is_staff=False` and `is_superuser=False`. Running `python manage.py createsuperuser` also assigns `role=admin`.
