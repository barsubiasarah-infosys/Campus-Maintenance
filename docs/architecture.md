# CampusFix System Architecture

## Component Architecture

CampusFix follows a three-tier client-server architecture built around a single Django/DRF backend serving both the Flutter Android client (REST + Token auth) and the web administration portal (server-rendered Django templates + session auth).

```mermaid
flowchart TB
    subgraph ClientTier ["Client Tier"]
        Mobile["Flutter Android App\n(Riverpod + GoRouter + Dio)\nRequester & Technician Workflows"]
        Browser["Web Browser\n(Admin Dashboard & Django Admin)\nChart.js KPIs, Triage, CSV, Users"]
    end

    subgraph AppTier ["Application Tier (Gunicorn + Django 5 / DRF)"]
        WebViews["Dashboard Web Views\n(Session Auth, CSRF, Brute-Force Lockout)"]
        APIRoutes["DRF API v1 + OpenAPI (/api/v1/, /api/docs/)"]
        AuthSec["ExpiringTokenAuthentication\nRole Permissions & Throttles"]
        ServiceLayer["Domain Service Layer\n(maintenance/services.py, accounts/services.py,\nreports/queries.py)"]
        WhiteNoise["WhiteNoise Static Assets\n(CompressedManifestStaticFilesStorage)"]
    end

    subgraph DataTier ["Data & Storage Tier"]
        Postgres[("PostgreSQL 16\nApp Tables + auth + cache_table")]
        MediaStorage[("Media Storage\nS3-Compatible Bucket in Prod / Local FS in Dev\nEvidence, Before & After Photos")]
    end

    Mobile -- "HTTPS REST JSON & Multipart\nAuthorization: Token <key>" --> APIRoutes
    Browser -- "HTTPS HTML Forms & GET\nSession Cookie + CSRF" --> WebViews
    Browser -- "Static CSS / JS" --> WhiteNoise
    APIRoutes --> AuthSec
    AuthSec --> ServiceLayer
    WebViews --> ServiceLayer
    ServiceLayer --> Postgres
    ServiceLayer --> MediaStorage
    Mobile -. "CachedNetworkImage GET" .-> MediaStorage
    Browser -. "<img> Thumbnail / Lightbox GET" .-> MediaStorage
```

---

## Mandatory End-to-End Demo Transaction Sequence

```mermaid
sequenceDiagram
    actor Req as Requester (Flutter)
    actor Tech as Technician (Flutter)
    actor Admin as Admin (Web Dashboard)
    participant API as Django / DRF + Services
    participant DB as PostgreSQL
    participant S3 as Object Storage (Media)

    Req->>API: POST /api/v1/requests/ (title, category, building, room, priority)
    API->>DB: Lock ReferenceCounter, insert ServiceRequest (submitted), Notify active admins
    API-->>Req: 201 Created (id, reference_no MR-YYYY-NNNN)

    Req->>API: POST /api/v1/requests/{id}/attachments/ (kind=evidence, image)
    API->>S3: Store validated UUID image (<5 MB, Pillow verified)
    API->>DB: Insert RequestAttachment
    API-->>Req: 201 Created (file_url)

    Admin->>API: POST /requests/{id}/actions/review/
    API->>DB: Update status=under_review, append StatusHistory, Notify requester
    API-->>Admin: 302 Redirect -> /requests/{id}/

    Admin->>API: POST /requests/{id}/actions/assign/ (technician=tech1, priority)
    API->>DB: Set technician, assigned_by, assigned_at, status=assigned, StatusHistory, Notify tech & requester
    API-->>Admin: 302 Redirect -> /requests/{id}/

    Tech->>API: POST /api/v1/requests/{id}/start/
    API->>DB: Set started_at, status=in_progress, StatusHistory, Notify requester
    API-->>Tech: 200 OK (available_actions: complete, add_note, add_photo)

    Tech->>API: POST /api/v1/requests/{id}/worklogs/ (notes)
    API->>DB: Insert WorkLog
    Tech->>API: POST /api/v1/requests/{id}/attachments/ (kind=before & after)
    API->>S3: Store before & after photos
    API->>DB: Insert RequestAttachment rows

    Tech->>API: POST /api/v1/requests/{id}/complete/ (completion_notes)
    API->>DB: Verify >=1 after photo, set completed_at & status=completed, StatusHistory, Notify requester
    API-->>Tech: 200 OK

    Req->>API: GET /api/v1/notifications/unread-count/ & /notifications/
    API-->>Req: Unread completion alert
    Req->>API: POST /api/v1/requests/{id}/acknowledge/
    API->>DB: Set acknowledged_at, closed_at, status=closed, StatusHistory, Notify requester
    API-->>Req: 200 OK (status=closed)
```

---

## Role and Permission Matrix

Enforced server-side by `accounts.permissions` (`IsRequesterRole`, `IsTechnicianRole`, `IsAdminRole`), queryset scoping in `maintenance/views.py`, `AdminRequiredMixin` in `dashboard/mixins.py`, and `User.save()` admin flag synchronization. Mobile UI buttons are driven strictly by the server-computed `available_actions` array.

| Capability / Resource | Requester | Technician | Administrator |
|---|---|---|---|
| Public requester signup (`POST /auth/register/`) | Self-register (`role=requester`) | N/A | N/A |
| Mobile login / profile / change password | Allowed (own) | Allowed (own) | Blocked on mobile UI (`AdminNoticeScreen`) |
| Web dashboard (`/`, `/requests/`, `/reports/`, etc.) | Denied (`403` / login redirect) | Denied (`403`) | Allowed |
| Django Admin (`/admin/`) | Denied (`is_staff=False`) | Denied (`is_staff=False`) | Allowed (`is_staff=True`, `is_superuser=True`) |
| Create service request (`POST /requests/`) | Allowed | Denied (`403`) | Denied (`403`) |
| List / view requests | Own submitted only (others -> `404`) | Assigned to self only (others -> `404`) | All requests |
| Edit submitted request (`PATCH /requests/{id}/`) | Own request, only when `submitted` | Denied | Denied |
| Upload `evidence` photo (max 5) | Own request, only when `submitted` | Denied | Denied |
| Upload `before` / `after` photo (max 5 each) | Denied | Assigned technician, only when `in_progress` | Denied |
| Add work log (`POST /requests/{id}/worklogs/`) | Denied | Assigned technician, only when `in_progress` | Denied |
| Transition: `review`, `assign`, `set-priority`, `close` | Denied (`403`) | Denied (`403`) | Allowed |
| Transition: `start`, `complete` | Denied (`403`) | Assigned technician only | Denied (`403`) |
| Transition: `acknowledge` (closes `completed`) | Owning requester | Denied (`403`) | Denied (`403`, uses `close`) |
| Lookups (`/buildings/`, `/rooms/`, `/categories/`) | Read active items | Read active items | Read active API + manage on web |
| `/technicians/`, `/reports/*`, CSV export, Master Data, Users | Denied (`403`) | Denied (`403`) | Allowed |
| `/notifications/*` | Own notifications only | Own notifications only | Own notifications only |

---

## Workflow State Machine

All transitions are linear forward progressions guarded inside `transaction.atomic()` with `select_for_update()` locking in `maintenance/services.py` (`ALLOWED_TRANSITIONS`). Skipping steps or transitioning backward raises `InvalidTransition` (`400 invalid_transition`).

```mermaid
stateDiagram-v2
    [*] --> submitted : Requester creates request<br/>(POST /requests/)

    submitted --> under_review : Admin<br/>POST .../review/
    under_review --> assigned : Admin (active technician required)<br/>POST .../assign/
    assigned --> in_progress : Assigned Technician<br/>POST .../start/
    in_progress --> completed : Assigned Technician<br/>(completion_notes + >=1 'after' photo)<br/>POST .../complete/
    completed --> closed : Owning Requester (POST .../acknowledge/)<br/>OR Admin (POST .../close/)
    closed --> [*]

    note right of submitted
        Requester: edit & upload evidence photos
        Admin: set_priority (logs StatusHistory)
    end note

    note right of in_progress
        Assigned Technician: add work logs &<br/>upload before / after photos
        Admin: set_priority (logs StatusHistory)
    end note
```

Admin priority updates via `set_priority()` are permitted in `submitted`, `under_review`, `assigned`, and `in_progress`, appending a `StatusHistory` row where `from_status == to_status` and notifying the assigned technician if present.

---

## Implemented Security Measures

1. **Expiring Token Authentication & Immediate Revocation (`accounts/authentication.py`, `accounts/services.py`)**
   - Mobile clients authenticate with `Authorization: Token <key>` backed by DRF tokens with a 7-day TTL (`TOKEN_TTL = timedelta(days=7)`).
   - Logging in rotates the previous token so only one mobile session stays active per account.
   - Changing a user's password or setting `is_active=False` immediately deletes any existing token in `User.save()` and invalidates active credentials (`401 token_expired` or `401 auth_failed`).
2. **Case-Insensitive Identity & Generic Auth Errors (`accounts/models.py`, `dashboard/auth.py`)**
   - Emails are normalized (`strip().lower()`) and enforced unique via `uniq_user_email_ci` on `LOWER(email)`.
   - Both API login and web login return the identical generic error (`"Invalid email or password."`) for unknown emails, wrong passwords, and inactive accounts to prevent user enumeration.
3. **API Rate Limiting & Web Brute-Force Lockout (`accounts/throttles.py`, `config/settings/base.py`, `dashboard/auth.py`)**
   - Public API endpoints enforce `LoginRateThrottle` (`10/min` per IP) and `RegisterRateThrottle` (`10/min` per IP); authenticated endpoints enforce `AuthenticatedUserRateThrottle` (`120/min` per user).
   - Web `/login/` uses `DatabaseCache` (`cache_table`) keyed by SHA-256 of normalized email + client IP: 5 failed attempts within 10 minutes trigger a 5-minute HTTP `429` lockout; successful login clears the failure counter.
   - Open redirect targets in `?next=` are rejected unless local and same-host via `get_safe_next_url()`.
4. **Row-Level Queryset Scoping & Role Guards**
   - Unscoped resource access for another requester's or unassigned technician's ticket returns `404 not_found` rather than leaking object existence, while admin-only routes return `403 permission_denied`.
   - Administrators cannot self-demote, self-deactivate, or deactivate/demote the last active administrator.
5. **Upload Validation (`maintenance/services.py`)**
   - Image attachments require `.jpg`, `.jpeg`, `.png`, or `.webp`, `size <= 5 MB` (and `> 0`), Pillow header + full image decode (`verify()` + `load()` with `MAX_IMAGE_PIXELS = 25_000_000`) to reject disguised files or decompression bombs, max 5 files per kind per request, and randomized UUID storage keys (`requests/<id>/<uuid><ext>`).
6. **CSV Formula Injection Protection (`dashboard/queries.py`)**
   - `sanitize_csv_cell()` prefixes values starting with `=`, `+`, `-`, or `@` (even after leading whitespace) with a single quote `'` before writing UTF-8 BOM CSV exports.
7. **Production Transport & Mobile Client Hardening (`config/settings/prod.py`, `mobile/lib/core/config/app_config.dart`)**
   - Production enforces `DEBUG = False`, `SECURE_SSL_REDIRECT = True` (exempting `/health/`), `SECURE_HSTS_SECONDS = 31536000` (with subdomains and preload), `SESSION_COOKIE_SECURE`, `CSRF_COOKIE_SECURE`, and `SECURE_CONTENT_TYPE_NOSNIFF`.
   - Flutter release builds (`kReleaseMode`) reject cleartext `http://` base URLs and ignore stored debug server overrides, communicating strictly over `https://` and never forwarding `Authorization` headers to external/mismatched origins.
