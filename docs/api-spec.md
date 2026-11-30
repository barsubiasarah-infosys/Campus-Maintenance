# CampusFix REST API Specification

This specification summarizes the REST API v1 contract defined in [docs/api/openapi.yaml](api/openapi.yaml), served under `/api/v1/` (plus unauthenticated `/health/` and OpenAPI views `/api/schema/` and `/api/docs/`).

---

## 1. Conventions, Authentication, Pagination, and Filters

### Authentication & Token Rules
- **Header format:** `Authorization: Token <key>`
- **Token lifetime (`TOKEN_TTL`):** 7 days from `token.created`. Expired tokens are deleted upon validation and return `401 Unauthorized` with error code `token_expired`.
- **Single active mobile session:** `POST /api/v1/auth/login/` deletes any previous token for that user and issues a fresh key.
- **Automatic invalidation:** `POST /api/v1/auth/logout/` deletes the caller's token (`204`). Changing a password rotates the token; deactivating an account (`is_active=False`) deletes the token immediately.
- **Rate limits (`DEFAULT_THROTTLE_RATES`):**
  - `POST /api/v1/auth/login/` — `10/min` per client IP (`LoginRateThrottle`)
  - `POST /api/v1/auth/register/` — `10/min` per client IP (`RegisterRateThrottle`)
  - Authenticated requests — `120/min` per authenticated user (`AuthenticatedUserRateThrottle`)

### Standard Error Envelope & Codes
Every DRF/domain API error returns JSON in a uniform envelope:

```json
{
  "error": {
    "code": "validation_error",
    "message": "Human-readable error summary.",
    "details": {
      "field_name": ["Specific validation error."]
    }
  }
}
```

| Error Code | HTTP Status | Trigger Condition |
|---|---|---|
| `validation_error` | `400` (or parse/media HTTP code) | Serializer/domain validation errors, inverted dates, malformed JSON, unsupported media type, missing requirements |
| `file_invalid` | `400` | Missing image, empty file, >5 MB, disallowed extension/content, corrupted/disguised image, or >5 photos per kind |
| `invalid_transition` | `400` | Out-of-order workflow step, editing non-`submitted` request, adding notes/photos in invalid stage |
| `auth_failed` | `401` | Missing/malformed `Authorization` header, invalid token, inactive user, bad login email/password |
| `token_expired` | `401` | Presented token is at or past its 7-day `TOKEN_TTL` |
| `permission_denied` | `403` | Authenticated user's role does not permit the action |
| `not_found` | `404` | Resource missing or excluded by role-based row scoping, or unmatched `/api/v1/...` path |
| `throttled` | `429` | Rate limit exceeded (`details.wait_seconds` populated when available) |

### Pagination Rules
- Default `PageNumberPagination` (`PAGE_SIZE = 20`) returns:
  ```json
  {
    "count": 25,
    "next": "https://.../api/v1/requests/?page=2",
    "previous": null,
    "results": []
  }
  ```
- **Paginated endpoints:** `GET /requests/`, `GET /requests/{id}/history/`, `GET /requests/{id}/attachments/`, `GET /requests/{id}/worklogs/`, `GET /notifications/`.
- **Unpaginated array/object endpoints:** `/buildings/`, `/rooms/`, `/categories/`, `/technicians/`, `/notifications/unread-count/`, and all `/reports/*` endpoints.

### Date Filter & Timezone Rules
- System timezone: `Asia/Manila` (`UTC+08:00`).
- Query parameters `created_after`, `created_before` (on requests/subresources) and `date_from`, `date_to` (on reports) accept either ISO date (`YYYY-MM-DD`) or ISO datetime:
  - Date-only start bounds (`created_after`, `date_from`) expand to `00:00:00` in `Asia/Manila`.
  - Date-only end bounds (`created_before`, `date_to`) expand to `23:59:59.999999` in `Asia/Manila`.
  - Naive datetimes are interpreted in `Asia/Manila`.
  - Inverted ranges (`date_from > date_to`) return `400 validation_error`.

---

## 2. Health & Authentication

| Method | Path | Allowed Role | Request Body / Query | Success Response | Error Codes |
|---|---|---|---|---|---|
| `GET` | `/health/` | Public (`AllowAny`) | None | `200`: `{"status": "ok", "database": "ok"}` | `503` if database unreachable |
| `POST` | `/api/v1/auth/login/` | Public (`AllowAny`) | `{"email", "password"}` (case-insensitive email) | `200`: `{"token", "expires_at", "user"}` | `400 validation_error`, `401 auth_failed`, `429 throttled` |
| `POST` | `/api/v1/auth/register/` | Public (`AllowAny`) | `{"first_name", "last_name", "email", "password", "confirm_password"}` (server hard-codes `role=requester`) | `201`: `{"token", "expires_at", "user"}` | `400 validation_error`, `429 throttled` |
| `POST` | `/api/v1/auth/logout/` | Authenticated | None | `204`: Empty body (token deleted) | `401 auth_failed` / `token_expired` |
| `GET` | `/api/v1/auth/me/` | Authenticated | None | `200`: `UserMe` (`id, email, first_name, last_name, role, phone, department`) | `401` |
| `PATCH` | `/api/v1/auth/me/` | Authenticated | Partial `first_name, last_name, phone, department` (`id, email, role` read-only) | `200`: Updated `UserMe` | `400`, `401` |
| `POST` | `/api/v1/auth/change-password/` | Authenticated | `{"old_password", "new_password"}` | `200`: `{"token", "expires_at"}` (rotates token) | `400 validation_error`, `401` |

---

## 3. Lookups & Technicians

| Method | Path | Allowed Role | Query Params | Success Response | Error Codes |
|---|---|---|---|---|---|
| `GET` | `/api/v1/buildings/` | Authenticated | None | `200`: Array of active `{id, name, code}` | `401` |
| `GET` | `/api/v1/rooms/` | Authenticated | Optional `building` (positive integer ID) | `200`: Array of active `{id, building, building_name, building_code, name, floor}` | `400 validation_error`, `401` |
| `GET` | `/api/v1/categories/` | Authenticated | None | `200`: Array of active `{id, name}` | `401` |
| `GET` | `/api/v1/technicians/` | Admin | None | `200`: Array of active technicians `{id, email, first_name, last_name, phone, department, open_jobs, completed_this_month}` | `401`, `403 permission_denied` |

---

## 4. Service Requests & Workflow Transitions

Queryset scoping on `/api/v1/requests/`: **Requesters** see only requests they created; **Technicians** see only requests assigned to them; **Administrators** see all requests. Accessing another user's out-of-scope ID returns `404 not_found`.

### Request CRUD & Querying

| Method | Path | Allowed Role | Body / Query Parameters | Success Response | Error Codes |
|---|---|---|---|---|---|
| `GET` | `/api/v1/requests/` | Authenticated (scoped) | Filters: `status`, `priority`, `category`, `building`, `technician`, `created_after`, `created_before`; `search` (`reference_no`, `title`, `description`); `ordering` (`created_at`, `priority`, `status`, `-created_at` default, `-priority` severity rank); `page` | `200`: `PaginatedServiceRequestList` | `400`, `401` |
| `POST` | `/api/v1/requests/` | Requester | `{"category", "building", "room"?, "title", "description", "priority"?}` (`priority` defaults to `medium`; `room` must be active and belong to `building`) | `201`: `ServiceRequestDetail` (`status=submitted`, `reference_no=MR-YYYY-NNNN`) | `400 validation_error`, `401`, `403 permission_denied` |
| `GET` | `/api/v1/requests/{id}/` | Authenticated (scoped) | Path `id` | `200`: `ServiceRequestDetail` (includes `attachments`, `work_logs`, `status_history`, `available_actions`) | `401`, `404 not_found` |
| `PATCH` | `/api/v1/requests/{id}/` | Owning Requester (`status=submitted`) | Partial `category, building, room, title, description, priority` | `200`: Updated `ServiceRequestDetail` | `400 validation_error` / `invalid_transition`, `401`, `403 permission_denied`, `404` |

### Workflow Actions

| Method | Path | Allowed Role | Request Body | Success Response | Error Codes |
|---|---|---|---|---|---|
| `POST` | `/api/v1/requests/{id}/review/` | Admin (`submitted`) | `{"note"?}` | `200`: `ServiceRequestDetail` (`under_review`) | `400 invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/assign/` | Admin (`under_review`) | `{"technician", "priority"?, "note"?}` | `200`: `ServiceRequestDetail` (`assigned`) | `400 validation_error` / `invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/set-priority/` | Admin (`submitted..in_progress`) | `{"priority", "note"?}` | `200`: `ServiceRequestDetail` (appends `StatusHistory`) | `400 validation_error` / `invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/start/` | Assigned Tech (`assigned`) | `{"note"?}` | `200`: `ServiceRequestDetail` (`in_progress`) | `400 invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/complete/` | Assigned Tech (`in_progress`) | `{"completion_notes", "note"?}` (requires >=1 `after` attachment) | `200`: `ServiceRequestDetail` (`completed`) | `400 validation_error` / `invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/acknowledge/` | Owning Requester (`completed`) | `{"note"?}` | `200`: `ServiceRequestDetail` (`closed`, sets `acknowledged_at` & `closed_at`) | `400 invalid_transition`, `401`, `403`, `404` |
| `POST` | `/api/v1/requests/{id}/close/` | Admin (`completed`) | `{"note"?}` | `200`: `ServiceRequestDetail` (`closed`, `acknowledged_at` stays `null`) | `400 invalid_transition`, `401`, `403`, `404` |

---

## 5. Request Subresources (Attachments, Work Logs, History)

All subresources inherit the parent request's row-level scoping (`404 not_found` for unauthorized requests) and return paginated lists (`PAGE_SIZE = 20`, default ordering `created_at` ascending).

| Method | Path | Allowed Role | Body / Query Parameters | Success Response | Error Codes |
|---|---|---|---|---|---|
| `GET` | `/api/v1/requests/{id}/attachments/` | Authenticated (scoped) | Filters: `kind`, `uploaded_by`; `ordering`, `page` | `200`: Paginated `RequestAttachment` (`id, request, kind, file_url, uploaded_by, created_at`) | `401`, `404` |
| `POST` | `/api/v1/requests/{id}/attachments/` | Owning Requester (`evidence` while `submitted`) or Assigned Tech (`before`/`after` while `in_progress`) | `multipart/form-data`: `file` (JPEG/PNG/WebP <= 5 MB), `kind` (`evidence`, `before`, `after`); max 5 per kind | `201`: `RequestAttachment` | `400 file_invalid` / `invalid_transition`, `401`, `403 permission_denied`, `404` |
| `GET` | `/api/v1/requests/{id}/worklogs/` | Authenticated (scoped) | Filters: `created_after`, `created_before`; `search` (`notes`); `ordering`, `page` | `200`: Paginated `WorkLog` (`id, request, technician, notes, created_at`) | `401`, `404` |
| `POST` | `/api/v1/requests/{id}/worklogs/` | Assigned Tech (`in_progress`) | `{"notes"}` | `201`: `WorkLog` | `400 validation_error` / `invalid_transition`, `401`, `403`, `404` |
| `GET` | `/api/v1/requests/{id}/history/` | Authenticated (scoped) | Filters: `to_status`, `changed_by`, `created_after`, `created_before`; `search` (`note`); `ordering`, `page` | `200`: Paginated `StatusHistory` (`id, request, from_status, to_status, changed_by, note, created_at`) | `401`, `404` |

---

## 6. Notifications

| Method | Path | Allowed Role | Request Body / Params | Success Response | Error Codes |
|---|---|---|---|---|---|
| `GET` | `/api/v1/notifications/` | Authenticated (own) | Query `page` | `200`: Paginated `Notification` (`id, request, reference_no, title, message, is_read, created_at`) ordered `-created_at, -id` | `401` |
| `POST` | `/api/v1/notifications/{id}/read/` | Authenticated (owner) | Path `id`; empty body | `200`: Updated `Notification` (`is_read: true`) | `401`, `404 not_found` |
| `POST` | `/api/v1/notifications/read-all/` | Authenticated (own) | Empty body | `200`: `{"unread_count": 0}` | `401` |
| `GET` | `/api/v1/notifications/unread-count/` | Authenticated (own) | None | `200`: `{"unread_count": <int>}` | `401` |

---

## 7. Reports (Administrator Only)

All report endpoints require `IsAdminRole` (`403 permission_denied` for non-admin roles) and accept optional `date_from` and `date_to` query parameters.

| Method | Path | Allowed Role | Response Structure | Error Codes |
|---|---|---|---|---|
| `GET` | `/api/v1/reports/summary/` | Admin | `current`: `{pending_count, in_progress_count, unresolved_count, oldest_unresolved[]}` (unfiltered live snapshot) + `range`: `{created_in_range, completed_in_range, unresolved_count, completed_count, by_status}` | `400 validation_error`, `401`, `403` |
| `GET` | `/api/v1/reports/turnaround/` | Admin | `created_to_completed` & `assigned_to_completed`: `{count, average_hours, median_hours}` (null hours when empty) | `400 validation_error`, `401`, `403` |
| `GET` | `/api/v1/reports/workload/` | Admin | Array of active technicians: `{id, email, first_name, last_name, phone, department, open_jobs, completed_this_month, completed_in_range}` | `400 validation_error`, `401`, `403` |
| `GET` | `/api/v1/reports/by-category/` | Admin | Array per category: `{id, name, is_active, total, pending_count, in_progress_count, unresolved_count, completed_count}` | `400 validation_error`, `401`, `403` |
| `GET` | `/api/v1/reports/by-building/` | Admin | Array per building: `{id, name, code, is_active, total, pending_count, in_progress_count, unresolved_count, completed_count}` | `400 validation_error`, `401`, `403` |
