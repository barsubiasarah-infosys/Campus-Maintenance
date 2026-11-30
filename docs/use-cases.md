# CampusFix Use-Case Model

## Actors

1. **Requester** — Students, faculty, and campus staff using the CampusFix Flutter mobile application to report maintenance problems, attach photos, monitor repair progress, and acknowledge completed repairs.
2. **Technician** — Campus maintenance staff using the CampusFix Flutter mobile application to view assigned jobs, begin work, record progress notes, upload before/after photographs, and mark jobs completed.
3. **Maintenance Administrator** — Facilities management personnel using the CampusFix Django web dashboard (and Django admin when needed) to triage requests, set priorities, assign active technicians, monitor workloads and turnaround metrics, export CSV reports, and manage master data and user accounts.

---

## Use-Case Diagram

```mermaid
flowchart LR
    Req(["Requester\n(Mobile App)"])
    Tech(["Technician\n(Mobile App)"])
    Admin(["Maintenance Administrator\n(Web Dashboard)"])

    subgraph CampusFix System
        UC1["Sign Up (Requester Self-Registration)"]
        UC2["Sign In / Sign Out"]
        UC3["Submit Request with Photos"]
        UC4["Track Status & Timeline"]
        UC5["Edit Submitted Request"]
        UC6["Acknowledge Resolution"]
        UC7["Receive & Read Notifications"]

        UC8["Review Request"]
        UC9["Assign Technician & Set Priority"]
        UC10["Close Completed Request"]
        UC11["View Dashboard & Reports"]
        UC12["Export CSV Reports & Requests"]
        UC13["Manage Master Data & Users"]

        UC14["Start Assigned Work"]
        UC15["Add Work Notes & Before/After Photos"]
        UC16["Complete Work"]
    end

    Req --- UC1
    Req --- UC2
    Req --- UC3
    Req --- UC4
    Req --- UC5
    Req --- UC6
    Req --- UC7

    Tech --- UC2
    Tech --- UC4
    Tech --- UC7
    Tech --- UC14
    Tech --- UC15
    Tech --- UC16

    Admin --- UC2
    Admin --- UC4
    Admin --- UC8
    Admin --- UC9
    Admin --- UC10
    Admin --- UC11
    Admin --- UC12
    Admin --- UC13
```

---

## Essential Use-Case Descriptions

### UC-01: Register Requester Account
- **Actor:** Requester (unauthenticated mobile user)
- **Preconditions:** User has the CampusFix mobile application and internet/API connectivity.
- **Main Flow:**
  1. On the mobile Sign In screen, the user taps **Create account**.
  2. The user enters `first_name`, `last_name`, `email`, `password`, and `confirm_password` and taps **Create account**.
  3. The system validates inputs locally and submits `POST /api/v1/auth/register/`.
  4. The backend creates an active account hard-coded with `role="requester"` (`is_staff=False`, `is_superuser=False`), issues a 7-day token, and returns `201 Created` with token, expiry, and user profile.
  5. The mobile app stores the token and routes directly to **My Requests**.
- **Alternate Flows:**
  - *Duplicate email (case-insensitive) or password validation failure:* Backend returns `400 validation_error`; the form displays field errors without clearing typed fields.
  - *Rate limit exceeded (>10/min):* Backend returns `429 throttled`.
- **Postconditions:** New requester account exists in PostgreSQL and the user is signed in.

### UC-02: Sign In
- **Actor:** Requester, Technician, or Maintenance Administrator
- **Preconditions:** Account exists and `is_active=True`.
- **Main Flow:**
  1. Mobile users (Requester/Technician) sign in at `LoginScreen` via `POST /api/v1/auth/login/`. Administrators sign in on the web at `/login/` via Django session authentication (`WebLoginView`).
  2. Email is trimmed and matched case-insensitively.
  3. On mobile, any previous API token for the user is rotated and stored securely with its 7-day `expires_at` timestamp; the router opens `RequesterShell` or `TechnicianShell`. On web, an 8-hour session cookie is set and the admin is redirected to `/` (or a validated local `next` path).
- **Alternate Flows:**
  - *Invalid credentials / inactive account:* Identical generic error (`Invalid email or password.`) is shown (`401 auth_failed` on API; inline error on web).
  - *Admin signs in on mobile:* Mobile displays `AdminNoticeScreen` directing them to the web dashboard.
  - *Non-admin signs in on web:* Web returns `403` notice (`NON_ADMIN_ERROR`) without creating a session.
  - *Brute-force / rate limit:* Web locks out `{ip, normalized_email}` for 5 minutes after 5 failed attempts in 10 minutes (`429`); API enforces `10/min` (`429 throttled`).
- **Postconditions:** Valid authenticated session/token is active.

### UC-03: Submit Request with Photos
- **Actor:** Requester
- **Preconditions:** Authenticated as `requester`. At least one active `Category` and `Building` exist.
- **Main Flow:**
  1. Requester taps **New request** (`+`), selects category, building, optional room (loaded dynamically for the building), priority, title, and description, and optionally attaches up to 5 evidence photos (camera or gallery).
  2. Mobile app sends `POST /api/v1/requests/`, creating the ticket in `submitted` status with an atomic reference number (`MR-YYYY-NNNN`) and notifying all active administrators.
  3. Mobile uploads each evidence photo sequentially to `POST /api/v1/requests/{id}/attachments/` with `kind="evidence"`.
  4. Mobile navigates to `RequestDetailScreen` for the newly created request.
- **Alternate Flows:**
  - *Photo upload fails partway:* Because the request is already created (`POST /requests/` succeeded), the UI retains the request and lets the user retry only the failed image uploads without duplicating the ticket.
  - *Invalid photo (>5 MB, disallowed extension, or invalid image bytes):* Backend returns `400 file_invalid`.
- **Postconditions:** Service request is saved in `submitted` status with attached evidence images.

### UC-04: Track Status and Timeline
- **Actor:** Requester, Technician, Maintenance Administrator
- **Preconditions:** Authenticated user has permission to view the request (owning requester, assigned technician, or administrator).
- **Main Flow:**
  1. User opens a request from **My Requests** (mobile), **My Jobs** (mobile), **Alerts**, or `/requests/` (web).
  2. System loads full request details (`ServiceRequestDetailSerializer` on API or `RequestDetailView` on web), grouped photos (`Evidence`, `Before`, `After`), technician work logs, and chronological `StatusHistory` events.
- **Alternate Flows:**
  - *Out-of-scope or missing request ID:* Backend returns `404 not_found`; mobile shows `"Request not found"`.
- **Postconditions:** User views real-time ticket state and full audit timeline.

### UC-05: Edit a Submitted Request
- **Actor:** Requester
- **Preconditions:** Owning requester views a request whose `status` is `submitted` (`"edit"` in `available_actions`).
- **Main Flow:**
  1. Requester taps **Edit** on `RequestDetailScreen`.
  2. Requester updates only modified fields (category, building, room, priority, title, description) and saves.
  3. Mobile sends `PATCH /api/v1/requests/{id}/` containing only changed fields; `update_submitted_request()` validates and saves changes.
- **Alternate Flows:**
  - *Request moved to `under_review` concurrently before save:* Backend returns `400 invalid_transition`; mobile refreshes details and shows the updated state.
- **Postconditions:** Submitted request fields are updated before admin review.

### UC-06: Acknowledge Resolution
- **Actor:** Requester
- **Preconditions:** Request status is `completed` and requester owns the request (`"acknowledge"` in `available_actions`).
- **Main Flow:**
  1. Requester reviews technician completion notes and after-repair photos.
  2. Requester taps **Acknowledge** and confirms via dialog (with optional feedback note).
  3. Mobile calls `POST /api/v1/requests/{id}/acknowledge/`.
  4. Service layer sets `status="closed"`, stamps both `acknowledged_at` and `closed_at`, writes an append-only `StatusHistory` record, and sends a notification.
- **Alternate Flows:**
  - *Request already closed by admin:* Backend returns `400 invalid_transition`; detail refreshes cleanly.
- **Postconditions:** Request transitions to `closed` with requester acknowledgment recorded.

### UC-07: Review Request
- **Actor:** Maintenance Administrator
- **Preconditions:** Request status is `submitted`; user is signed in to the web dashboard (or admin API client).
- **Main Flow:**
  1. Administrator opens the request detail page (`/requests/{id}/`).
  2. Administrator enters an optional review note and clicks **Start review** (POST `/requests/{id}/actions/review/` or API `POST /api/v1/requests/{id}/review/`).
  3. Service layer moves status from `submitted` to `under_review`, records `StatusHistory`, and notifies the requester.
- **Alternate Flows:**
  - *Concurrent or forged action:* `InvalidTransition` is caught and an inline error message is displayed without crashing.
- **Postconditions:** Request enters `under_review` and is eligible for technician assignment.

### UC-08: Assign Technician and Set Priority
- **Actor:** Maintenance Administrator
- **Preconditions:** For assignment, request status is `under_review` and at least one active technician exists. For priority adjustment, status is `submitted`, `under_review`, `assigned`, or `in_progress`.
- **Main Flow:**
  1. On `/requests/{id}/`, administrator chooses an active technician from the workload-annotated dropdown, optionally adjusts priority and adds an assignment note, and submits **Assign technician**.
  2. Alternatively, administrator uses **Change priority** on any non-completed request (`set_priority()`).
  3. Service layer assigns `technician`, sets `assigned_by` and `assigned_at`, transitions status to `assigned`, writes `StatusHistory`, and notifies both the technician and requester.
- **Alternate Flows:**
  - *Technician inactive or invalid role:* Rejected with `400 validation_error`.
  - *Priority changed after assignment:* `StatusHistory` records `from_status == to_status` with `"Priority changed from X to Y"`, and notifies the assigned technician.
- **Postconditions:** Technician receives the job and priority reflects current urgency.

### UC-09: Start Work
- **Actor:** Technician
- **Preconditions:** Request status is `assigned` and `technician == current_user` (`"start"` in `available_actions`).
- **Main Flow:**
  1. Technician selects a job from the **Assigned** tab of **My Jobs**.
  2. Technician taps **Start work** and confirms (with optional note).
  3. Mobile calls `POST /api/v1/requests/{id}/start/`.
  4. Service layer sets `started_at`, moves status to `in_progress`, writes `StatusHistory`, and notifies the requester.
- **Alternate Flows:**
  - *Unauthorized technician or non-assigned status:* Rejected (`403` / `400`).
- **Postconditions:** Job moves to **In progress** and unlocks technician progress updates.

### UC-10: Add Notes and Photos
- **Actor:** Technician (while `in_progress`) or Requester (evidence photos while `submitted`)
- **Preconditions:** Actor has permission and request is in the required stage (`in_progress` for technician `before`/`after` photos and work logs; `submitted` for requester `evidence` photos).
- **Main Flow:**
  1. On `RequestDetailScreen`, technician taps **Add note** to post via `POST /api/v1/requests/{id}/worklogs/`, or taps **Add photo** to upload `before` or `after` images via `POST /api/v1/requests/{id}/attachments/`.
  2. Existing uploaded count per kind is enforced up to 5 photos.
- **Alternate Flows:**
  - *Limit of 5 photos reached or invalid image:* Rejected with `400 file_invalid`; partial upload retry allows recovering failed files individually.
- **Postconditions:** Progress notes and staged inspection/repair photos are persisted and visible across mobile and web.

### UC-11: Complete Work
- **Actor:** Technician
- **Preconditions:** Request status is `in_progress` and actor is the assigned technician.
- **Main Flow:**
  1. Technician taps **Mark completed**, opening `CompleteJobScreen`.
  2. Technician enters mandatory `completion_notes` and attaches at least one `after` photo (unless an `after` photo was already uploaded).
  3. Mobile uploads any newly picked `after` photos first, then calls `POST /api/v1/requests/{id}/complete/`.
  4. Service layer validates non-empty completion notes and >= 1 `after` attachment in the database, stamps `completed_at`, updates status to `completed`, logs `StatusHistory`, and notifies the requester to review and acknowledge.
- **Alternate Flows:**
  - *Missing notes or zero `after` photos:* Rejected locally or by backend (`400 validation_error`), preserving typed input so the technician can correct and retry.
- **Postconditions:** Job transitions to `completed` and moves to the technician's **Done** tab.

### UC-12: Close Completed Request (Admin Close)
- **Actor:** Maintenance Administrator
- **Preconditions:** Request status is `completed`.
- **Main Flow:**
  1. Administrator clicks **Close request** on `/requests/{id}/` (or calls `POST /api/v1/requests/{id}/close/`).
  2. Service layer sets `status="closed"` and `closed_at` without setting `acknowledged_at`, records `StatusHistory`, and notifies the requester.
- **Postconditions:** Ticket is closed administratively.

### UC-13: View Dashboard and Reports
- **Actor:** Maintenance Administrator
- **Preconditions:** Signed in to the web dashboard as `admin`.
- **Main Flow:**
  1. Administrator opens `/` (Dashboard) or `/reports/` (Reports), or `/technicians/` (Technicians).
  2. Administrator switches date preset (`7d`, `30d`, `this_month`, or `custom` `date_from`/`date_to` in `Asia/Manila`).
  3. System aggregates current backlog snapshot (pending, in-progress, unresolved, oldest unresolved), range counts, average and median turnaround hours (`PERCENTILE_CONT(0.5)`), technician workload, daily request trend, category breakdown, and building breakdown.
- **Alternate Flows:**
  - *Malformed or inverted date range:* Banner alert displays (`"Please enter a valid date range."`) and view safely falls back to last 30 days.
- **Postconditions:** Management KPIs and Chart.js visualizations render consistently with the API report endpoints.

### UC-14: Export CSV
- **Actor:** Maintenance Administrator
- **Preconditions:** Signed in on `/requests/` or `/reports/`.
- **Main Flow:**
  1. Administrator applies desired filters or date range and triggers `?export=csv`.
  2. Django writes a UTF-8 BOM (`\ufeff`) CSV download (capped at 5,000 rows on `/requests/`) with `sanitize_csv_cell()` prefixing `' ` before `=`, `+`, `-`, or `@` to neutralize spreadsheet formula injection.
- **Postconditions:** Sanitized `.csv` report downloads in the browser.

### UC-15: Manage Master Data and Users
- **Actor:** Maintenance Administrator
- **Preconditions:** Signed in as `admin` on `/master-data/` or `/users/`.
- **Main Flow:**
  1. On `/master-data/` (tabs: `buildings`, `rooms`, `categories`), administrator creates, edits, or activates/deactivates records (`POST .../toggle/`).
  2. On `/users/`, administrator searches/filters users, creates staff/requester accounts, edits profile/roles, toggles `is_active`, or sets a temporary password.
- **Alternate Flows:**
  - *Protected self/last-admin guard:* Administrator cannot deactivate or demote themselves or the last active `admin`.
  - *Token revocation:* Changing password or deactivating a user immediately deletes their active DRF token so mobile sessions are signed out on the next API call.
- **Postconditions:** Reference tables and accounts remain consistent without breaking historical request links.

### UC-16: Receive Notifications
- **Actor:** Requester, Technician (and Administrator via notification model)
- **Preconditions:** Authenticated on mobile.
- **Main Flow:**
  1. Unread badge on the bottom **Alerts** tab fetches `GET /api/v1/notifications/unread-count/` on load and `AppLifecycleState.resumed`.
  2. Opening **Alerts** loads paginated alerts from `GET /api/v1/notifications/`.
  3. Tapping a notification marks it read (`POST /api/v1/notifications/{id}/read/`) and opens `/requests/{id}` if linked; tapping **Mark all read** calls `POST /api/v1/notifications/read-all/`.
- **Postconditions:** Read state and unread badge stay synchronized.
