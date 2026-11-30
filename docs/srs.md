# CampusFix Software Requirements Specification (SRS)

**Project Title:** Campus Facility Maintenance and Service Request Management System (CampusFix)  
**Group Name:** \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  
**Members:**  
1. \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  
2. \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  
3. \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  
4. \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  

**Adviser:** \_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_  

---

## 1. Introduction

### 1.1 Purpose
This Software Requirements Specification (SRS) defines the functional, non-functional, interface, and verification requirements for **CampusFix**, our campus facility maintenance and service request management platform. It serves as the authoritative technical baseline for implementation, testing, deployment, and capstone defense evaluation.

### 1.2 Scope
CampusFix replaces fragmented manual maintenance reporting (paper forms, messaging threads, and spreadsheets) with a centralized system comprising:
1. A **Django / Django REST Framework backend and PostgreSQL database** managing authentication, role-based access control, service request lifecycles, append-only audit logs, notifications, turnaround analytics, and CSV reporting.
2. A **web-based Administration Dashboard** for maintenance administrators to triage incoming issues, assign technicians, inspect photographic evidence, analyze turnaround and workload metrics, export CSV reports, and manage master data and users.
3. An **Android mobile application (Flutter)** enabling campus requesters to self-register, submit issues with evidence photos, monitor real-time status timelines, receive alerts, and acknowledge completed work, and enabling field technicians to start assigned work, log progress notes, upload before/after photographs, and mark jobs completed.

### 1.3 Definitions and Acronyms
- **API:** Application Programming Interface (`/api/v1/`)
- **DRF:** Django REST Framework
- **ERD:** Entity-Relationship Diagram
- **KPI:** Key Performance Indicator
- **Manila Time:** `Asia/Manila` (`UTC+08:00`), used consistently for date-range boundaries, reference numbering years, and display formatting
- **RBAC:** Role-Based Access Control (`requester`, `technician`, `admin`)
- **Reference Number (`MR-YYYY-NNNN`):** Unique sequential annual ticket identifier issued atomically per request
- **TTL:** Time to Live (`7 days` for DRF API tokens)

---

## 2. Problem Statement and Measurable Objectives

### 2.1 Problem Statement
Campus facility issues—such as electrical faults, plumbing leaks, damaged classroom furniture, and IT equipment failures—are frequently reported inconsistently without precise location details, photographic proof, or unified tracking. Maintenance administrators lack real-time visibility into pending backlogs, technician workloads, and resolution turnaround times, while requesters have no reliable feedback loop to confirm repairs have been completed.

### 2.2 Measurable Objectives
Our system achieves the following implemented and verified targets:
- **Structured 6-State Workflow:** Enforce a linear, auditable lifecycle across all `6` workflow states (`submitted` -> `under_review` -> `assigned` -> `in_progress` -> `completed` -> `closed`) with server-side actor and prerequisite guards.
- **Strict 3-Role Separation:** Enforce `3` distinct roles (`requester`, `technician`, `admin`) across web views and REST endpoints, isolating mobile API access from web admin controls.
- **Traceable Visual Verification:** Require structured photo categorization (`evidence`, `before`, `after`, up to `5` per kind at max `5 MB` each) and require at least `1` `after` photo plus `completion_notes` before a job can be marked `completed`.
- **Automated Performance Analytics:** Compute live backlog counts (`pending`, `in_progress`, `unresolved`), daily trend series, category/building breakdowns, technician `open_jobs` / `completed_this_month`, and both average and median (`PERCENTILE_CONT(0.5)`) turnaround hours across created-to-completed and assigned-to-completed intervals.
- **Automated Quality Assurance:** Verify behavior with **`121` backend automated tests** (models, APIs, concurrency, permissions, web dashboard, CSV sanitization, reporting) and **`255` Flutter mobile automated tests** (networking, token security, controllers, widgets, routing, multi-viewport layout) plus zero static analysis issues.

---

## 3. User Classes and Operating Environment

### 3.1 User Classes
| User Class | Interface Used | Primary Responsibilities |
|---|---|---|
| **Requester** | Flutter Android App | Self-register account, submit requests with building/room/category/evidence photos, edit requests before review, track progress, view notifications, acknowledge completion |
| **Technician** | Flutter Android App | Review assigned jobs (`Assigned`, `In progress`, `Done`), start work, record progress `WorkLog` notes, upload `before`/`after` photos, submit completion notes and close-out photo |
| **Maintenance Administrator** | Django Web Dashboard + `/admin/` | Sign in via web session, triage requests (`review`, `assign`, `set_priority`, `close`), monitor dashboard KPIs/charts, export sanitized CSVs, manage buildings/rooms/categories and user accounts |

### 3.2 Operating Environment
- **Backend Runtime:** Python `3.12.7`, Django `5.x`, Django REST Framework, Gunicorn WSGI server, WhiteNoise static file middleware (`CompressedManifestStaticFilesStorage`).
- **Database & Cache:** PostgreSQL `16+` hosting relational application data plus `cache_table` (`DatabaseCache`).
- **Media Storage:** S3-compatible object storage (`django-storages` with `MEDIA_STORAGE_BACKEND=s3`, e.g., Backblaze B2 or Cloudflare R2) in production; local filesystem storage in development.
- **Web Client:** Modern desktop/mobile web browsers supporting HTML5, CSS, and Chart.js (loaded on `/` and `/reports/`).
- **Mobile Client:** Flutter Android release APK (`arm64-v8a` / `arm`), connecting strictly over `https://` in release builds and storing tokens via encrypted platform secure storage (`flutter_secure_storage`).

---

## 4. Functional Requirements

### Module 1: User and Role Management (`FR-1`)
- **FR-1.1:** Users authenticate using case-insensitive email addresses and passwords via `POST /api/v1/auth/login/` (mobile) or `/login/` (web).
- **FR-1.2:** Public requester self-registration (`POST /api/v1/auth/register/` and mobile **Create account** flow) creates active accounts hard-coded as `role=requester` with case-insensitive duplicate-email rejection (`uniq_user_email_ci`). Technician and Administrator accounts remain strictly admin-managed.
- **FR-1.3:** Authenticated users can read and update allowed profile fields (`first_name`, `last_name`, `phone`, `department`) via `GET/PATCH /api/v1/auth/me/`, and change passwords (`POST /api/v1/auth/change-password/`), immediately rotating tokens.
- **FR-1.4:** Administrators can create users, edit profiles/roles, activate/deactivate accounts, and set temporary passwords on `/users/`, protected against self-demotion/self-deactivation and last-active-admin removal.
- **FR-1.5:** Changing a user's password or setting `is_active=False` automatically deletes any active API token.

### Module 2: Service Requests (`FR-2`)
- **FR-2.1:** Requesters submit maintenance requests with category, building, optional room, priority (`low`, `medium`, `high`, `urgent`), title (max 120 chars), and description.
- **FR-2.2:** Each created request receives a concurrency-safe annual reference code (`MR-YYYY-NNNN`) via `ReferenceCounter` and enters `submitted` status.
- **FR-2.3:** Owning requesters may edit requests (`PATCH /api/v1/requests/{id}/`) strictly while status remains `submitted`.
- **FR-2.4:** Request lists and details are row-scoped by role: requesters see only their submissions; technicians see only assigned jobs; administrators see all requests.

### Module 3: Classification & Facility Master Data (`FR-3`)
- **FR-3.1:** Authenticated mobile clients retrieve active buildings, active rooms (filtered by building ID), and active categories via unpaginated lookup endpoints.
- **FR-3.2:** Creating or editing a request validates that the chosen category, building, and room are active and that any selected room belongs to the selected building.
- **FR-3.3:** Administrators manage buildings (uppercased unique codes), rooms (unique name per building), and categories via `/master-data/`, using `is_active` toggles rather than destructive deletes.

### Module 4: Photographic Images & Attachments (`FR-4`)
- **FR-4.1:** Attachments are classified as `evidence` (uploaded by owning requester while `submitted`), or `before` / `after` (uploaded by assigned technician while `in_progress`).
- **FR-4.2:** Uploads must be `.jpg`, `.jpeg`, `.png`, or `.webp`, non-empty, `<= 5 MB`, Pillow-verified as genuine images (`MAX_IMAGE_PIXELS = 25_000_000`), capped at `5` attachments per kind per request, and saved under randomized UUID keys.
- **FR-4.3:** Mobile uploads preserve created requests on partial photo failure and allow retrying individual failed photos without duplicating the ticket.

### Module 5: Technician Assignment & Priority Handling (`FR-5`)
- **FR-5.1:** Administrators retrieve active technicians annotated with live `open_jobs` and `completed_this_month` counts.
- **FR-5.2:** Administrators assign an `under_review` request to an active technician (optionally updating priority and attaching a note), stamping `assigned_by` and `assigned_at`. Database check constraint `chk_sr_technician_required_when_assigned` forbids downstream statuses without a technician.
- **FR-5.3:** Administrators may update request priority (`set_priority`) during `submitted`, `under_review`, `assigned`, or `in_progress`, recording a `StatusHistory` entry and notifying an assigned technician.

### Module 6: Workflow Lifecycle & Transitions (`FR-6`)
- **FR-6.1:** All transitions follow `submitted` -> `under_review` (admin) -> `assigned` (admin) -> `in_progress` (assigned technician) -> `completed` (assigned technician) -> `closed` (owning requester `acknowledge` or admin `close`).
- **FR-6.2:** Every transition runs inside `transaction.atomic()` with `select_for_update()` locking and rejects invalid jumps or wrong actors (`InvalidTransition` / `NotAllowed`).
- **FR-6.3:** Request details expose `available_actions` computed server-side for the caller; mobile clients render action buttons strictly from `available_actions`.

### Module 7: Technician Updates & Completion (`FR-7`)
- **FR-7.1:** Assigned technicians may start work (`assigned` -> `in_progress`), setting `started_at`.
- **FR-7.2:** While `in_progress`, assigned technicians append chronological `WorkLog` notes and upload `before`/`after` photos.
- **FR-7.3:** Completing a request requires non-empty `completion_notes` and at least `1` uploaded `after` attachment, setting `completed_at` and transitioning to `completed`.

### Module 8: Notifications (`FR-8`)
- **FR-8.1:** The service layer creates `Notification` entries automatically for active admins upon request creation, for requesters on workflow progression, and for technicians on assignment or priority update.
- **FR-8.2:** Mobile apps poll `/api/v1/notifications/unread-count/` for the bottom navigation **Alerts** badge (including on `AppLifecycleState.resumed`) and allow marking single or all alerts read.

### Module 9: Audit Trail & Administrative Reporting (`FR-9`)
- **FR-9.1:** `StatusHistory` is strictly append-only across model `save()`/`delete()` and queryset `update()`/`delete()` methods.
- **FR-9.2:** Admin web pages (`/`, `/technicians/`, `/reports/`) and `/api/v1/reports/*` compute matching backlog metrics, average/median turnaround hours, technician workloads, daily trends (zero-filled in `Asia/Manila`), and category/building breakdowns.
- **FR-9.3:** Web exports on `/requests/` (up to `5,000` rows) and `/reports/` output UTF-8 BOM CSV files with spreadsheet formula prefixes neutralized (`sanitize_csv_cell()`).

---

## 5. Non-Functional Requirements

- **NFR-1 Security:** Passwords hashed with Django's PBKDF2 validators (min 8 chars); API tokens expire after `7 days`; API throttles enforce `10/min` on login/register and `120/min` on authenticated users; web `/login/` enforces a 5-failure/10-min cache lockout (`5-min` lock); production enforces `HTTPS`, `HSTS` (`31536000s`), secure cookies, and CSRF protection; release Android builds reject cleartext `http://` URLs.
- **NFR-2 Performance:** List and detail queries use `select_related`, `prefetch_related`, and database indexes (`idx_sr_status`, `idx_sr_priority`, `idx_sr_requester`, `idx_sr_technician`, `idx_sr_created_at`, `idx_attachment_request_kind`, `idx_notif_user_read_created`) to prevent N+1 query scaling; paginated API lists return `20` items per page; mobile image uploads downscale/compress via `maxWidth: 1600`, `imageQuality: 80`.
- **NFR-3 Usability:** Mobile UI verifies clean responsive rendering without overflow at `360x640`, `390x844`, and `600x960` at `1.3x` text scaling, clear loading skeletons, empty states, offline banners, and inline error preservation.
- **NFR-4 Reliability:** Atomic transactions and `select_for_update()` prevent duplicate reference numbers and conflicting concurrent workflow transitions; `/health/` verifies live database connectivity for Render probes (`200` / `503`).
- **NFR-5 Maintainability:** Domain logic is centralized in modular service layers (`maintenance/services.py`, `accounts/services.py`, `reports/queries.py`) with OpenAPI 3 documentation (`docs/api/openapi.yaml`) and `376` automated tests (`121` backend + `255` mobile).

---

## 6. Constraints and Assumptions

- Public internet connectivity (`https://`) is required when connecting the release Android APK to the Render deployment; free-tier Render services idle after 15 minutes and need a `/health/` wake-up call (`~30-60s`).
- Render free-tier web containers use ephemeral local disks, so `MEDIA_STORAGE_BACKEND=s3` object storage (Backblaze B2 / Cloudflare R2) is assumed in production to preserve uploaded images across restarts.
- Administrators must deactivate or rotate demo account credentials (`DEMO_PASSWORD`) on public deployments after the defense.

---

## 7. Requirements Traceability Matrix

| Req ID | Requirement Summary | Implemented Module / Files | Verification Tests (`docs/test-cases.md`) |
|---|---|---|---|
| `FR-1` | Auth, Requester Signup, Token TTL, Admin Users | `accounts/models.py`, `views.py`, `services.py`, `dashboard/views.py`, `mobile/.../auth` | `BE-01`–`BE-05`, `BE-14`, `BE-20`, `MB-01`, `MB-03`, `MB-05`–`MB-08` |
| `FR-2` | Create, Edit (`submitted`), List, Detail, Scoping | `maintenance/models.py`, `views.py`, `filters.py`, `mobile/.../requests` | `BE-08`, `BE-09`, `BE-16`, `MB-09`–`MB-11` |
| `FR-3` | Active Lookups & Web Master Data | `facilities/models.py`, `views.py`, `dashboard/views.py`, `lookups_repository.dart` | `BE-06`, `BE-19`, `MB-10` |
| `FR-4` | Staged Photo Uploads, Validation & Retry | `maintenance/services.py` (`add_attachment`), `mobile/.../photo_picker.dart` | `BE-09`, `BE-10`, `MB-04`, `MB-10`, `MB-12` |
| `FR-5` | Technician Workload Lookup, Assignment, Priority | `accounts/views.py`, `maintenance/services.py`, `dashboard/views.py` | `BE-07`, `BE-09`, `BE-17` |
| `FR-6` | 6-State Linear Workflow & `available_actions` | `maintenance/services.py` (`transition_request`), `mobile/.../request_detail_screen.dart` | `BE-07`, `BE-08`, `BE-09`, `BE-17`, `MB-11`, `MB-12` |
| `FR-7` | Start Work, Work Logs, Completion Gate | `maintenance/services.py` (`add_worklog`, `complete`), `mobile/.../technician` | `BE-07`, `BE-10`, `MB-12` |
| `FR-8` | In-App Notifications & Unread Count Badge | `notifications/models.py`, `views.py`, `mobile/.../notifications` | `BE-11`, `MB-13` |
| `FR-9` | Append-Only Audit, Reports, KPIs & CSV Export | `maintenance/models.py` (`StatusHistory`), `reports/queries.py`, `dashboard/queries.py` | `BE-08`, `BE-12`, `BE-13`, `BE-15`, `BE-16`, `BE-18` |
| `NFR-1`–`NFR-5` | Throttling, Lockout, Prod Security, Health, Viewports | `config/settings/prod.py`, `dashboard/auth.py`, `config/views.py`, `m12_polish_and_viewports_test.dart` | `BE-01`–`BE-04`, `BE-12`, `BE-14`, `MB-01`–`MB-03`, `MB-14`, `MN-01` |
