# CampusFix Data Dictionary

This data dictionary documents every application table, column, constraint, and default value in the CampusFix PostgreSQL schema based directly on our Django models and migrations.

---

## 1. `accounts_user` (`accounts.models.User`)

Custom user model extending Django's `AbstractUser` with `username = None` and `USERNAME_FIELD = "email"`.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique user identifier |
| `email` | `VARCHAR(254)` (`EmailField`) | No | — | `UNIQUE`, `uniq_user_email_ci` (`UNIQUE` on `LOWER(email)`) | Login identifier; trimmed and lowercased automatically |
| `password` | `VARCHAR(128)` | No | — | — | PBKDF2-hashed password |
| `first_name` | `VARCHAR(150)` (`CharField`) | No | — | Required (`REQUIRED_FIELDS`) | User given name |
| `last_name` | `VARCHAR(150)` (`CharField`) | No | — | Required (`REQUIRED_FIELDS`) | User family name |
| `role` | `VARCHAR(20)` (`CharField`) | No | `'requester'` | Indexed (`db_index=True`); choices: `requester`, `technician`, `admin` | Application role controlling mobile and web permissions |
| `phone` | `VARCHAR(20)` (`CharField`) | No | `''` | `blank=True` | Contact phone number |
| `department` | `VARCHAR(120)` (`CharField`) | No | `''` | `blank=True` | Campus college, office, or maintenance unit |
| `is_active` | `BOOLEAN` | No | `True` | — | Soft-enable flag; setting `False` deletes API token |
| `is_staff` | `BOOLEAN` | No | `False` | Synced to `role == 'admin'` on `save()` | Grants access to Django admin (`/admin/`) |
| `is_superuser` | `BOOLEAN` | No | `False` | Synced to `role == 'admin'` on `save()` | Grants full Django admin permissions |
| `last_login` | `TIMESTAMPTZ` | Yes | `NULL` | Nullable | Timestamp of most recent API or web login |
| `date_joined` | `TIMESTAMPTZ` | No | `timezone.now` | — | Timestamp when the account was created |

Join tables created by `AbstractUser`: `accounts_user_groups` (`user_id`, `group_id`) and `accounts_user_user_permissions` (`user_id`, `permission_id`).

---

## 2. `authtoken_token` (`rest_framework.authtoken.models.Token`)

DRF token table storing one active bearer token per user, validated with a 7-day expiration (`TOKEN_TTL = timedelta(days=7)`) in `ExpiringTokenAuthentication`.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `key` | `VARCHAR(40)` (`CharField`) | No | Generated hex key | Primary Key | Token sent in `Authorization: Token <key>` |
| `user_id` | `BIGINT` (`OneToOneField`) | No | — | `UNIQUE`, FK -> `accounts_user(id)` (`ON DELETE CASCADE`) | Owner of the token |
| `created` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | — | Issue timestamp used to evaluate 7-day `TOKEN_TTL` expiry |

---

## 3. `facilities_building` (`facilities.models.Building`)

Campus building lookup table managed by administrators via the web dashboard and `/admin/`.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique building identifier |
| `name` | `VARCHAR(120)` (`CharField`) | No | — | `UNIQUE`; trimmed on `clean()` / `save()` | Display name of the building (e.g., `Science`) |
| `code` | `VARCHAR(20)` (`CharField`) | No | — | `UNIQUE`; trimmed and uppercased on `clean()` / `save()` | Short building code (e.g., `SCI`, `ADM`) |
| `is_active` | `BOOLEAN` (`BooleanField`) | No | `True` | — | Controls availability in mobile dropdowns and creation |

---

## 4. `facilities_room` (`facilities.models.Room`)

Optional room or specific area inside a campus building.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique room identifier |
| `building_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `facilities_building(id)` (`ON DELETE PROTECT`) | Parent building containing the room |
| `name` | `VARCHAR(80)` (`CharField`) | No | — | `uniq_room_building_name` (`UNIQUE` on `building_id, name`); trimmed on save | Room name or label (e.g., `Room 101 - Lecture Hall A`) |
| `floor` | `VARCHAR(20)` (`CharField`) | No | `''` | `blank=True`; trimmed on save | Floor label (e.g., `GF`, `1F`, `2F`) |
| `is_active` | `BOOLEAN` (`BooleanField`) | No | `True` | — | Controls availability in mobile lookups |

---

## 5. `facilities_category` (`facilities.models.Category`)

Maintenance work category taxonomy (seeded initially by migration `facilities/0002_seed_categories.py` with Electrical, Plumbing, Furniture, Classroom, Building/Structure, IT Equipment, Other).

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique category identifier |
| `name` | `VARCHAR(80)` (`CharField`) | No | — | `UNIQUE`; trimmed on `clean()` / `save()` | Maintenance category name |
| `is_active` | `BOOLEAN` (`BooleanField`) | No | `True` | — | Controls availability for new request submissions |

---

## 6. `maintenance_referencecounter` (`maintenance.models.ReferenceCounter`)

Concurrency-safe counter backing annual reference numbers (`MR-<YYYY>-<NNNN>`).

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Surrogate key |
| `year` | `INTEGER` (`PositiveIntegerField`) | No | — | `UNIQUE` | Local `Asia/Manila` calendar year |
| `last_number` | `INTEGER` (`PositiveIntegerField`) | No | `0` | `>= 0` | Latest sequential request number issued for that year |

---

## 7. `maintenance_servicerequest` (`maintenance.models.ServiceRequest`)

Core maintenance ticket tracking the 6-state lifecycle (`submitted` -> `under_review` -> `assigned` -> `in_progress` -> `completed` -> `closed`).

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique service request identifier |
| `reference_no` | `VARCHAR(20)` (`CharField`) | No | — | `UNIQUE` | Human-readable code formatted as `MR-YYYY-NNNN` |
| `requester_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `accounts_user(id)` (`ON DELETE PROTECT`); `idx_sr_requester` | Requester who submitted the request |
| `category_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `facilities_category(id)` (`ON DELETE PROTECT`) | Maintenance category |
| `building_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `facilities_building(id)` (`ON DELETE PROTECT`) | Target campus building |
| `room_id` | `BIGINT` (`ForeignKey`) | Yes | `NULL` | FK -> `facilities_room(id)` (`ON DELETE PROTECT`); must belong to `building_id` | Optional target room |
| `title` | `VARCHAR(120)` (`CharField`) | No | — | Max 120 chars | Short issue summary |
| `description` | `TEXT` (`TextField`) | No | — | — | Detailed description of the maintenance issue |
| `priority` | `VARCHAR(16)` (`CharField`) | No | `'medium'` | `idx_sr_priority`; choices: `low`, `medium`, `high`, `urgent` | Urgency/severity priority level |
| `status` | `VARCHAR(20)` (`CharField`) | No | `'submitted'` | `idx_sr_status`; choices: `submitted`, `under_review`, `assigned`, `in_progress`, `completed`, `closed` | Current workflow status |
| `technician_id` | `BIGINT` (`ForeignKey`) | Yes | `NULL` | FK -> `accounts_user(id)` (`ON DELETE PROTECT`); `idx_sr_technician`; `chk_sr_technician_required_when_assigned` | Assigned field technician (mandatory once `assigned`) |
| `assigned_by_id` | `BIGINT` (`ForeignKey`) | Yes | `NULL` | FK -> `accounts_user(id)` (`ON DELETE PROTECT`) | Administrator who assigned the technician |
| `review_note` | `TEXT` (`TextField`) | No | `''` | `blank=True` | Latest admin review/assignment note |
| `assigned_at` | `TIMESTAMPTZ` (`DateTimeField`) | Yes | `NULL` | Nullable | Timestamp when transitioned to `assigned` |
| `started_at` | `TIMESTAMPTZ` (`DateTimeField`) | Yes | `NULL` | Nullable | Timestamp when technician started work (`in_progress`) |
| `completed_at` | `TIMESTAMPTZ` (`DateTimeField`) | Yes | `NULL` | Nullable | Timestamp when technician marked `completed` |
| `closed_at` | `TIMESTAMPTZ` (`DateTimeField`) | Yes | `NULL` | Nullable | Timestamp when transitioned to `closed` |
| `acknowledged_at` | `TIMESTAMPTZ` (`DateTimeField`) | Yes | `NULL` | Nullable | Timestamp when requester acknowledged completion (stays `NULL` if closed by admin) |
| `completion_notes` | `TEXT` (`TextField`) | No | `''` | `blank=True` | Required summary entered by technician on completion |
| `created_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | `idx_sr_created_at` | Submission timestamp |
| `updated_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now` | — | Last modification timestamp |

---

## 8. `maintenance_requestattachment` (`maintenance.models.RequestAttachment`)

Photo evidence (`evidence`, `before`, `after`) attached to a service request. Files are saved with UUID filenames under `requests/<request_id>/<uuid><ext>`, validated up to 5 MB (`.jpg`, `.jpeg`, `.png`, `.webp`) and capped at 5 photos per kind per request.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique attachment identifier |
| `request_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `maintenance_servicerequest(id)` (`ON DELETE CASCADE`); `idx_attachment_request_kind` | Parent service request |
| `file` | `VARCHAR(100)` (`ImageField`) | No | — | Stored in local disk (`dev`) or S3 bucket (`prod`) | Relative storage path/key for the image file |
| `kind` | `VARCHAR(16)` (`CharField`) | No | — | `idx_attachment_request_kind`; choices: `evidence`, `before`, `after` | Attachment stage classification |
| `uploaded_by_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `accounts_user(id)` (`ON DELETE PROTECT`) | User who uploaded the photo |
| `created_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | — | Upload timestamp |

---

## 9. `maintenance_worklog` (`maintenance.models.WorkLog`)

Technician progress notes recorded while a request is `in_progress`.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique work-log entry identifier |
| `request_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `maintenance_servicerequest(id)` (`ON DELETE CASCADE`) | Parent service request |
| `technician_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `accounts_user(id)` (`ON DELETE PROTECT`) | Assigned technician who wrote the note |
| `notes` | `TEXT` (`TextField`) | No | — | — | Field work note body |
| `created_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | — | Entry creation timestamp |

---

## 10. `maintenance_statushistory` (`maintenance.models.StatusHistory`)

Append-only audit trail recording every workflow state transition and administrative priority change (`from_status == to_status` when priority changes).

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique history event identifier |
| `request_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `maintenance_servicerequest(id)` (`ON DELETE PROTECT`) | Audited service request |
| `from_status` | `VARCHAR(20)` (`CharField`) | No | `''` | `blank=True`; choices match `ServiceRequest.Status` | Status prior to transition (matches `to_status` on priority changes) |
| `to_status` | `VARCHAR(20)` (`CharField`) | No | — | Choices match `ServiceRequest.Status` | Status resulting from transition |
| `changed_by_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `accounts_user(id)` (`ON DELETE PROTECT`) | User who triggered the transition or priority update |
| `note` | `TEXT` (`TextField`) | No | `''` | `blank=True` | Reason or summary note (auto-filled for priority changes) |
| `created_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | — | Event timestamp |

---

## 11. `notifications_notification` (`notifications.models.Notification`)

In-app alerts delivered to users upon request submission and status/priority events.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `id` | `BIGINT` (`BigAutoField`) | No | Auto-increment | Primary Key | Unique notification identifier |
| `user_id` | `BIGINT` (`ForeignKey`) | No | — | FK -> `accounts_user(id)` (`ON DELETE CASCADE`); `idx_notif_user_read_created` | Recipient user |
| `request_id` | `BIGINT` (`ForeignKey`) | Yes | `NULL` | FK -> `maintenance_servicerequest(id)` (`ON DELETE CASCADE`); nullable | Associated service request (if applicable) |
| `title` | `VARCHAR(160)` (`CharField`) | No | — | — | Short notification heading |
| `message` | `TEXT` (`TextField`) | No | — | — | Notification body text |
| `is_read` | `BOOLEAN` (`BooleanField`) | No | `False` | `idx_notif_user_read_created` | Read status flag for badge calculation |
| `created_at` | `TIMESTAMPTZ` (`DateTimeField`) | No | `auto_now_add` | `idx_notif_user_read_created` | Creation timestamp |

---

## 12. `cache_table` (Django `DatabaseCache`)

Created by `python manage.py createcachetable` for persistent rate-limiting and web login lockout state across workers.

| Column | Type | Null | Default | Constraints / Indexes | Meaning |
|---|---|---|---|---|---|
| `cache_key` | `VARCHAR(255)` | No | — | Primary Key | Prefixed throttle or lockout cache key |
| `value` | `TEXT` | No | — | — | Pickled/encoded counter or lockout value |
| `expires` | `TIMESTAMPTZ` | No | — | Indexed by Django cache backend | Cache entry expiration timestamp |
