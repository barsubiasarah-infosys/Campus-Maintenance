# CampusFix User Manual

This guide provides step-by-step operating instructions and troubleshooting tips for **Requesters**, **Technicians**, and **Maintenance Administrators**. Screenshot placeholders match the image filenames indexed in [docs/wireframes.md](wireframes.md).

---

## 1. Requester Guide (Android Mobile App)

### 1.1 Sign Up (`Create account`)
1. Launch **CampusFix** on your Android device. On the **Sign in** screen, tap **Create account** at the bottom.
2. Enter your **First name**, **Last name**, **Email address**, **Password** (minimum 8 characters, not entirely numeric or common), and **Confirm password**.
3. Tap **Create account**. Your account is registered immediately with Requester access and signed into **My Requests**.

*Screenshot to add:* `docs/images/mobile-signup.png`

### 1.2 Sign In
1. Enter your registered email address (case-insensitive) and password, then tap **Sign in**.
2. Your session stays active for up to 7 days without re-entering credentials.

*Screenshot to add:* `docs/images/mobile-login.png`

### 1.3 View & Filter My Requests
1. After sign-in, you land on **My Requests** (`Requests` tab).
2. Use the horizontal status chips (`All`, `Submitted`, `Under review`, `Assigned`, `In progress`, `Completed`, `Closed`) to filter your tickets.
3. Pull down to refresh, or scroll to the bottom to load older pages automatically.

*Screenshot to add:* `docs/images/mobile-requests.png`

### 1.4 Submit a New Maintenance Request
1. Tap the **New request** (`+`) floating action button on **My Requests**.
2. Select a **Category** (e.g., Electrical, Plumbing) and **Building**.
3. Optionally select a **Room** (the room list automatically updates for the selected building).
4. Choose a **Priority** (`Low`, `Medium`, `High`, `Urgent`), then enter a concise **Title** (up to 120 characters) and **Description**.
5. Under **Evidence photos**, tap **Camera** or **Gallery** to attach up to **5 photos** (JPEG, PNG, or WebP, max 5 MB each).
6. Tap **Submit request**. If a photo fails to upload on a weak network, the created ticket is preserved—tap **Retry failed photos** to finish uploading without duplicating your request.

*Screenshot to add:* `docs/images/mobile-new-request.png`

### 1.5 Track Progress, Edit (`Submitted` Only), & Acknowledge Resolution
1. Tap any request card to open **Request Detail**. You will see location metadata, current status and priority badges, categorized **Evidence / Before / After** photo thumbnails (tap any photo for full-screen zoom), technician work logs, and the chronological status timeline.
2. While the status is still **Submitted**, tap **Edit** to update fields or **Add photo** to attach more evidence photos (up to 5 total).
3. Once a technician completes the repair (**Completed**), review the completion notes and **After** photos, then tap **Acknowledge**. Confirm the dialog (and optionally add a short note) to mark the request **Closed**.

*Screenshot to add:* `docs/images/mobile-request-detail.png`

### 1.6 Alerts & Profile Management
1. Open the **Alerts** tab to view status notifications; the red badge on the Alerts icon displays your unread count. Tap a notification to open its request and mark it read, or tap **Mark all read**.
2. Open the **Profile** tab to edit your name, phone number, or department, change your password (your session refreshes automatically), or sign out.

*Screenshots to add:* `docs/images/mobile-alerts.png`, `docs/images/mobile-profile.png`

### Common Requester Errors
| Message / Symptom | Meaning & Resolution |
|---|---|
| `"A user with that email already exists."` | That email is already registered; sign in instead or use another address. |
| `"Invalid email or password."` | Check spelling or contact an administrator for a temporary password reset. |
| `"This site is for administrators..."` / `"Please use the web dashboard"` | Admin accounts cannot run requester workflows on mobile; use the web portal. |
| `"A service request may only be edited while its status is 'submitted'."` | An administrator already began reviewing the ticket; submit a follow-up request or contact facilities if changes are urgent. |
| Photo upload rejected (`file_invalid`) | Ensure the file is JPEG/PNG/WebP under 5 MB and you have fewer than 5 photos of that type. |
| Offline banner shown at top | Device has no internet connection; reconnect and pull to refresh or tap **Retry**. |

---

## 2. Technician Guide (Android Mobile App)

### 2.1 Sign In & Navigate My Jobs
1. Sign in with your technician email and password on the mobile app. (Technician accounts are created by administrators—contact your supervisor if you cannot log in.)
2. You land on **My Jobs** (`Jobs` tab) with three status tabs:
   - **Assigned:** Newly dispatched jobs ready to start.
   - **In progress:** Active repairs currently underway.
   - **Done:** Completed and closed jobs for reference.

*Screenshot to add:* `docs/images/mobile-jobs.png`

### 2.2 Start Work, Record Work Logs & Capture Before/After Photos
1. Open a ticket from **Assigned** to review the requester's name, building/room, priority, and **Evidence** photos.
2. Tap **Start work** and confirm to move the ticket into **In progress**.
3. While **In progress**, use the action buttons at the bottom of Request Detail:
   - **Add note:** Record diagnostic findings, parts replaced, or repair actions as chronological work logs.
   - **Add photo:** Choose **Before** (pre-repair condition) or **After** (completed repair condition) and attach up to 5 photos per type from camera or gallery.

### 2.3 Complete a Job
1. Once repairs are finished, tap **Mark completed** on Request Detail to open the **Complete job** screen.
2. Enter detailed **Completion notes** summarizing the work performed.
3. Ensure at least **one After photo** is attached (either uploaded earlier or picked directly on the Complete job screen).
4. Tap **Submit completion**. The app uploads any pending after photos and marks the request **Completed**, notifying the requester to acknowledge.

*Screenshot to add:* `docs/images/mobile-complete-job.png`

### Common Technician Errors
| Message / Symptom | Meaning & Resolution |
|---|---|
| `"Completion notes are required..."` / `"At least one 'after' photo attachment is required..."` | Fill in completion notes and attach at least one `After` photo before submitting. |
| `"Only the assigned technician may..."` / `"Request not found"` | Another technician was reassigned to that ticket; refresh **My Jobs**. |
| `"Too many requests. Please try again later."` | Login rate limit (`10/min`) reached; wait 60 seconds before retrying. |

---

## 3. Maintenance Administrator Guide (Web Dashboard)

### 3.1 Sign In
1. Navigate to `https://<your-service-host>/login/` in a desktop or mobile web browser.
2. Enter your administrator email and password and click **Sign in**. Web sessions stay active for 8 hours.
3. To sign out securely, use the **Sign out** button in the top/navigation bar (`POST /logout/`).

*Screenshot to add:* `docs/images/web-login.png`

### 3.2 Monitor Dashboard Overview
- Opening `/` presents four live KPI cards (**Pending**, **In progress**, **Completed in range**, **Average turnaround**), a date-range selector (`7d`, `30d`, `This month`, or `Custom` Manila dates), Chart.js **Requests over time** and **By category** charts, active technician workload summary, recent 5 requests, and oldest unresolved tickets.

*Screenshot to add:* `docs/images/web-dashboard.png`

### 3.3 Triage Requests (`/requests/` and `/requests/<id>/`)
1. Open **Requests** (`/requests/`) to filter tickets via status tabs, priority, category, building, technician, date bounds, ordering (`created_at`, `priority`, `status`), or keyword search (`reference_no`, `title`, `description`). Click **Export CSV** to download up to 5,000 filtered rows safely.
2. Click any reference number (`MR-YYYY-NNNN`) to open **Request Detail** (`/requests/<id>/`):
   - Inspect Evidence, Before, and After thumbnails (click to open full-screen lightbox).
   - **Submitted -> Under review:** Add an optional review note and click **Start review**.
   - **Under review -> Assigned:** Pick an active technician (open job count shown beside each name), optionally update priority and add an instruction note, and click **Assign technician**.
   - **Update Priority:** Available while `submitted`, `under_review`, `assigned`, or `in_progress`; automatically writes an audit entry and alerts the assigned technician.
   - **Close Request:** On `completed` tickets not yet acknowledged by the requester, administrators may close the ticket directly.

*Screenshots to add:* `docs/images/web-requests.png`, `docs/images/web-request-detail.png`

### 3.4 Technicians & Reports
- **Technicians (`/technicians/`):** View open job counts, completions this month, and average turnaround hours per active technician.
- **Reports (`/reports/`):** Switch between `7d`, `30d`, `This month`, and `Custom` dates to inspect average & median turnaround times, status counts, technician workload, category totals, building totals, and Chart.js visualizations. Use **Export CSV** to download a multi-section sanitized CSV summary.

*Screenshots to add:* `docs/images/web-technicians.png`, `docs/images/web-reports.png`

### 3.5 Master Data & User Management
- **Master Data (`/master-data/`):** Switch tabs between **Buildings** (name + auto-uppercased unique code), **Rooms** (building, room name, floor, optional building filter), and **Categories**. Add, edit, or **Activate / Deactivate** items safely without breaking existing tickets.
- **Users (`/users/`):** Filter users by search text, role, or active status. Create new Requester, Technician, or Administrator accounts, edit roles/details, **Activate / Deactivate** users, or click **Set temporary password** (immediately signs out active mobile tokens for security). You cannot deactivate or demote your own account or the last active administrator.
- **Django Admin (`/admin/`):** Full database administration for superusers/administrators (`role=admin`).

*Screenshots to add:* `docs/images/web-master-data.png`, `docs/images/web-users.png`

### Common Administrator Errors
| Message / Symptom | Meaning & Resolution |
|---|---|
| `"Too many attempts. Please try again in a few minutes."` (`429`) | Five wrong password attempts occurred for your IP + email within 10 minutes; wait 5 minutes for the lockout window to expire. |
| `"This site is for administrators. Please use the CampusFix mobile app."` (`403`) | A requester or technician account tried to sign into `/login/`; use an account with `role=admin`. |
| `"Please enter a valid date range."` | Check that `date_from <= date_to` and uses valid `YYYY-MM-DD` format; dashboard falls back to Last 30 days. |
| `"Cannot deactivate the last active administrator."` | At least one other active administrator must exist before deactivating or demoting an admin account. |
| Photos fail to load thumbnails in production | Verify `MEDIA_STORAGE_BACKEND=s3`, bucket credentials, and bucket public access or `AWS_QUERYSTRING_AUTH=True` on Render. |
