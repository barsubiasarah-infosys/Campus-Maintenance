# CampusFix Entity-Relationship Diagram (ERD)

Our relational database schema is implemented in PostgreSQL using Django models across `accounts`, `facilities`, `maintenance`, `notifications`, and Django REST Framework's `authtoken` app.

## Core Schema Diagram

```mermaid
erDiagram
    accounts_user {
        bigint id PK
        varchar email UK "Lowercased, uniq_user_email_ci"
        varchar password
        varchar first_name
        varchar last_name
        varchar role "requester | technician | admin"
        varchar phone
        varchar department
        boolean is_active
        boolean is_staff
        boolean is_superuser
        timestamptz last_login
        timestamptz date_joined
    }

    authtoken_token {
        varchar key PK
        bigint user_id FK "OneToOne, CASCADE"
        timestamptz created "Expires after 7 days (TOKEN_TTL)"
    }

    facilities_building {
        bigint id PK
        varchar name UK
        varchar code UK "Uppercased"
        boolean is_active
    }

    facilities_room {
        bigint id PK
        bigint building_id FK "PROTECT"
        varchar name
        varchar floor
        boolean is_active
    }

    facilities_category {
        bigint id PK
        varchar name UK
        boolean is_active
    }

    maintenance_referencecounter {
        bigint id PK
        int year UK
        int last_number
    }

    maintenance_servicerequest {
        bigint id PK
        varchar reference_no UK "Format MR-YYYY-NNNN"
        bigint requester_id FK "PROTECT"
        bigint category_id FK "PROTECT"
        bigint building_id FK "PROTECT"
        bigint room_id FK "Nullable, PROTECT"
        bigint technician_id FK "Nullable, PROTECT"
        bigint assigned_by_id FK "Nullable, PROTECT"
        varchar title
        text description
        varchar priority "low | medium | high | urgent"
        varchar status "submitted | under_review | assigned | in_progress | completed | closed"
        text review_note
        timestamptz assigned_at "Nullable"
        timestamptz started_at "Nullable"
        timestamptz completed_at "Nullable"
        timestamptz closed_at "Nullable"
        timestamptz acknowledged_at "Nullable"
        text completion_notes
        timestamptz created_at
        timestamptz updated_at
    }

    maintenance_requestattachment {
        bigint id PK
        bigint request_id FK "CASCADE"
        bigint uploaded_by_id FK "PROTECT"
        varchar file "ImageField upload path"
        varchar kind "evidence | before | after"
        timestamptz created_at
    }

    maintenance_worklog {
        bigint id PK
        bigint request_id FK "CASCADE"
        bigint technician_id FK "PROTECT"
        text notes
        timestamptz created_at
    }

    maintenance_statushistory {
        bigint id PK
        bigint request_id FK "PROTECT, append-only"
        bigint changed_by_id FK "PROTECT"
        varchar from_status
        varchar to_status
        text note
        timestamptz created_at
    }

    notifications_notification {
        bigint id PK
        bigint user_id FK "CASCADE"
        bigint request_id FK "Nullable, CASCADE"
        varchar title
        text message
        boolean is_read
        timestamptz created_at
    }

    accounts_user ||--o| authtoken_token : "owns session token"
    facilities_building ||--o{ facilities_room : "contains"
    facilities_category ||--o{ maintenance_servicerequest : "classifies"
    facilities_building ||--o{ maintenance_servicerequest : "located in"
    facilities_room ||--o{ maintenance_servicerequest : "optional room"
    accounts_user ||--o{ maintenance_servicerequest : "submits (requester)"
    accounts_user ||--o{ maintenance_servicerequest : "assigned to (technician)"
    accounts_user ||--o{ maintenance_servicerequest : "assigned by (admin)"
    maintenance_servicerequest ||--o{ maintenance_requestattachment : "has photos"
    accounts_user ||--o{ maintenance_requestattachment : "uploads"
    maintenance_servicerequest ||--o{ maintenance_worklog : "logs work on"
    accounts_user ||--o{ maintenance_worklog : "authored by (technician)"
    maintenance_servicerequest ||--o{ maintenance_statushistory : "audits transitions"
    accounts_user ||--o{ maintenance_statushistory : "changed by"
    accounts_user ||--o{ notifications_notification : "receives"
    maintenance_servicerequest ||--o{ notifications_notification : "triggers"
```

Note: `maintenance_referencecounter` is a standalone atomic sequence table per calendar year used by `next_reference_no()` when generating `ServiceRequest.reference_no` (`MR-<YYYY>-<NNNN>`). It has no direct foreign-key column pointing to `maintenance_servicerequest`.

---

## Integrity Constraints and Indexes

### 1. Case-Insensitive Unique Email (`accounts_user`)
- The database enforces a functional unique constraint `uniq_user_email_ci` over `LOWER(email)` alongside the `unique=True` column constraint on `email`.
- `UserManager.normalize_email()` strips whitespace and lowercases addresses on creation, natural-key lookup (`get_by_natural_key`), registration, and `User.clean()` / `User.save()`.
- Role synchronization in `User.save()` guarantees `role == "admin"` sets `is_staff=True` and `is_superuser=True`, while `requester` and `technician` always have `is_staff=False` and `is_superuser=False`.
- Modifying a user's password or setting `is_active=False` automatically deletes any existing `authtoken_token` row for that user.

### 2. Technician Assignment Check Constraint (`maintenance_servicerequest`)
- Database check constraint `chk_sr_technician_required_when_assigned` requires:
  ```sql
  status IN ('submitted', 'under_review') OR technician_id IS NOT NULL
  ```
- This prevents any service request from entering `assigned`, `in_progress`, `completed`, or `closed` without an assigned technician at both the service layer and database layer.

### 3. Composite Uniqueness on Facilities (`facilities_room`)
- `uniq_room_building_name` enforces uniqueness across `(building_id, name)` so different buildings may share a room name (e.g., `Room 101`), while duplicate room names inside the same building are rejected.
- `Building.code` is stripped and uppercased on `clean()` and `save()` and indexed as unique.

### 4. Protected Foreign Keys vs. Cascading Deletes
- **Protected (`ON DELETE PROTECT`)**:
  - `facilities_room.building_id` -> `facilities_building`
  - `maintenance_servicerequest.{requester_id, category_id, building_id, room_id, technician_id, assigned_by_id}`
  - `maintenance_requestattachment.uploaded_by_id`
  - `maintenance_worklog.technician_id`
  - `maintenance_statushistory.{request_id, changed_by_id}`
  - Master data records (`Building`, `Room`, `Category`) and user accounts with historical activity are deactivated via `is_active=False` instead of hard deletion so audit trails remain intact.
- **Cascading (`ON DELETE CASCADE`)**:
  - `authtoken_token.user_id` -> `accounts_user`
  - `maintenance_requestattachment.request_id` -> `maintenance_servicerequest`
  - `maintenance_worklog.request_id` -> `maintenance_servicerequest`
  - `notifications_notification.{user_id, request_id}` -> `accounts_user`, `maintenance_servicerequest`

### 5. Append-Only Audit Log (`maintenance_statushistory`)
- `StatusHistory` enforces strict immutability in the application model and queryset manager (`StatusHistoryQuerySet`):
  - Calling `save()` on an instance with an existing primary key raises `PermissionError`.
  - Calling `delete()` on an instance or `update()` / `delete()` on a `StatusHistoryQuerySet` raises `PermissionError`.

### 6. Concurrency-Safe Reference Number Counter (`maintenance_referencecounter`)
- `next_reference_no()` runs inside `transaction.atomic()`, locking the row for the local `Asia/Manila` year with `select_for_update()` (handling first-insert races cleanly via nested savepoint and `IntegrityError` fallback), incrementing `last_number`, and formatting `MR-<YYYY>-<last_number:04d}`.

### 7. Performance Indexes
- `idx_sr_status` on `maintenance_servicerequest(status)`
- `idx_sr_priority` on `maintenance_servicerequest(priority)`
- `idx_sr_requester` on `maintenance_servicerequest(requester_id)`
- `idx_sr_technician` on `maintenance_servicerequest(technician_id)`
- `idx_sr_created_at` on `maintenance_servicerequest(created_at)`
- `idx_attachment_request_kind` on `maintenance_requestattachment(request_id, kind)`
- `idx_notif_user_read_created` on `notifications_notification(user_id, is_read, created_at)`
- `accounts_user.role` carries `db_index=True`

---

## Appendix: Supporting Infrastructure Table (`cache_table`)

Django's database cache backend (`django.core.cache.backends.db.DatabaseCache`, created by `python manage.py createcachetable`) stores API rate-limiting counters (`LoginRateThrottle`, `RegisterRateThrottle`, `AuthenticatedUserRateThrottle`) and web dashboard login lockout keys (`web_login_fail:*`, `web_login_lock:*`).

```mermaid
erDiagram
    cache_table {
        varchar cache_key PK "Up to 255 characters"
        text value "Serialized counter or lock marker"
        timestamptz expires "Expiration timestamp"
    }
```

Standard Django authentication/session tables (`auth_group`, `auth_permission`, `django_content_type`, `django_session`, `django_admin_log`, and user permission join tables) are also created by Django's built-in migrations for web session authentication and `/admin/`.
