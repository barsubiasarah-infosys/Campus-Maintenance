# CampusFix REST API Reference & Postman Guide

This directory contains the exported OpenAPI 3.0 specification and Postman files for the Campus Facility Maintenance and Service Request Management System API:

- [openapi.yaml](file:///d:/capstone-workspace/campus-maintenance/docs/api/openapi.yaml) — OpenAPI 3.0 schema for `/api/v1/` and `/health/`.
- [campusfix.postman_collection.json](file:///d:/capstone-workspace/campus-maintenance/docs/api/campusfix.postman_collection.json) — Postman v2.1 collection organized by role (`Requester`, `Admin`, `Technician`).
- [campusfix.postman_environment.json](file:///d:/capstone-workspace/campus-maintenance/docs/api/campusfix.postman_environment.json) — Postman environment defining `base_url`, `requester_token`, `admin_token`, `technician_token`, and `request_id`.

---

## 1. Importing into Postman

1. Open Postman and click **Import**.
2. Select both `campusfix.postman_collection.json` and `campusfix.postman_environment.json`.
3. In the top-right environment selector, choose **CampusFix Local Development**.
4. Make sure the Django server is running (`python manage.py runserver`) and demo accounts are seeded (`python manage.py seed_demo`). If your local `DEMO_PASSWORD` in `backend/.env` differs from the placeholder in the login request bodies, update the `"password"` field in the three login requests.
5. Each role folder has its own login request (`1.1 Requester Login`, `2.1 Admin Login`, `3.1 Technician Login`) with a Postman test script that saves the issued token into its dedicated variable (`requester_token`, `admin_token`, `technician_token`). `1.6 Create Service Request` automatically saves the newly created request ID into `request_id`.
6. **Note on Multipart File Uploads:** Before sending `1.8 Upload Evidence Photo` or `3.5 Upload After Photo`, open the request's **Body -> form-data** tab in Postman and choose a local `.jpg`, `.png`, or `.webp` image ($\le 5\text{ MB}$) for the `file` field.

---

## 2. Authentication Header

All authenticated `/api/v1/` endpoints use DRF Token authentication via the `Authorization` header:

```http
Authorization: Token <key>
```

- Tokens are valid for **7 days** from creation.
- Logging in issues a new token and deletes any previous token for that user (one active mobile session per user).
- Changing a user's password or deactivating their account immediately revokes their token.
- An expired token returns HTTP `401` with error code `token_expired`.

---

## 3. Paginated List Endpoints

The following collection and sub-resource list endpoints use `PageNumberPagination` (`page_size = 20`) and return items inside a `results` array:

- `GET /api/v1/requests/`
- `GET /api/v1/requests/{id}/history/`
- `GET /api/v1/requests/{id}/attachments/`
- `GET /api/v1/requests/{id}/worklogs/`
- `GET /api/v1/notifications/`

Paginated response shape:

```json
{
  "count": 25,
  "next": "http://127.0.0.1:8000/api/v1/requests/?page=2",
  "previous": null,
  "results": []
}
```

*(Note: `GET /api/v1/requests/{id}/` also embeds the full `attachments`, `work_logs`, and `status_history` lists for single-request detail views.)*

---

## 4. Date Filtering & Reporting Semantics (`Asia/Manila`)

Date query parameters (`created_after` and `created_before` on requests, history, and work logs; `date_from` and `date_to` on `/api/v1/reports/...`) accept either a plain date (`YYYY-MM-DD`) or a full ISO 8601 datetime:

- **Start bound (`created_after` / `date_from` = `YYYY-MM-DD`):** Interpreted as `00:00:00` at the start of that day in `Asia/Manila` (`>=`).
- **End bound (`created_before` / `date_to` = `YYYY-MM-DD`):** Interpreted as `23:59:59.999999` at the end of that day in `Asia/Manila` (`<=`), so the entire calendar day is included.
- **Full ISO 8601 datetime:** Used as given (naive datetimes are interpreted in `Asia/Manila`).
- **Invalid date or `date_from > date_to`:** Returns HTTP `400` with `error.code = "validation_error"`.

### How `date_from` and `date_to` Apply to Reports

- **Current backlog metrics ignore `date_from`/`date_to`:**
  - `GET /api/v1/reports/summary/` returns a `current` block (`pending_count`, `in_progress_count`, `unresolved_count`, and `oldest_unresolved` top 10) computed over all current requests regardless of the date filter.
  - `GET /api/v1/reports/workload/` always returns each active technician's current `open_jobs` snapshot (`assigned` + `in_progress`) and `completed_this_month` (current `Asia/Manila` calendar month).
- **Incoming request metrics filter by `created_at` within the range:**
  - `summary.range.created_in_range`, `summary.range.unresolved_count`, `summary.range.completed_count`, and `summary.range.by_status`
  - `GET /api/v1/reports/by-category/`
  - `GET /api/v1/reports/by-building/`
  - Across all incoming-request breakdowns, `completed_count` counts `completed` + `closed` requests so `unresolved_count + completed_count == total`.
- **Completed work metrics filter by `completed_at` within the range:**
  - `summary.range.completed_in_range`
  - `GET /api/v1/reports/turnaround/` (`created_to_completed` and `assigned_to_completed` average and median hours)
  - `workload[].completed_in_range`

---

## 5. Error Envelope & Error Codes

Every error response across `/api/v1/` returns the same JSON envelope:

```json
{
  "error": {
    "code": "validation_error",
    "message": "Human-readable summary of the error.",
    "details": {}
  }
}
```

| `error.code` | Typical HTTP Status | Description |
|---|---|---|
| `validation_error` | `400`, `405`, `415` | Invalid field values, missing required input, malformed JSON, wrong HTTP method, or unsupported media type |
| `auth_failed` | `401` | Invalid login credentials, missing/malformed `Authorization` header, invalid token, or inactive user |
| `token_expired` | `401` | Token has exceeded its 7-day lifetime |
| `permission_denied` | `403` | Authenticated user's role or ownership does not allow the action |
| `not_found` | `404` | Resource or endpoint does not exist (or is outside the caller's role scope) |
| `invalid_transition` | `400` | Workflow transition or status-dependent action is not valid from the request's current status |
| `file_invalid` | `400` | Uploaded attachment is empty, exceeds 5 MB, uses a disallowed format, fails Pillow verification, or exceeds 5 attachments per kind |
| `throttled` | `429` | Rate limit exceeded (`10/min` per IP on login; `120/min` for authenticated users) |
