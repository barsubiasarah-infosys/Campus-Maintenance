# CampusFix 8-Minute Acceptance Demonstration Script

This script guides our 8-minute live capstone defense demonstration against the deployed Render environment (`https://campusfix-api-bjjo.onrender.com`) using our signed Android release APK and the web administration portal.

---

## 1. Pre-Demo Checklist (15–20 Minutes Before Defense)

1. **Wake the Render Free Web Service:**
   ```powershell
   Invoke-RestMethod -Uri "https://campusfix-api-bjjo.onrender.com/health/" -TimeoutSec 90
   ```
   Wait for `{"status": "ok", "database": "ok"}` (free instances take ~30–60 seconds to wake after 15 minutes idle).
2. **Verify Backblaze B2 Photo Rendering:** Open `https://campusfix-api-bjjo.onrender.com/` in the presenter browser, sign in as `admin@campusfix.test`, open a seeded closed request (e.g., `MR-2026-0001`), and verify Evidence, Before, and After thumbnails load cleanly without broken image icons.
3. **Ensure Clean Seed Data (If Prior Dry Runs Dirtied Records):** Run `manage.py seed_demo --reset --force` in a temporary PowerShell session configured with the remote database and `DEMO_PASSWORD` environment variables (never store passwords in tracked files).
4. **Verify Demo Accounts (Password Read From `DEMO_PASSWORD` Environment Variable):**
   | Role | Email | Usage During Demo |
   |---|---|---|
   | Administrator | `admin@campusfix.test` | Browser portal (`/` and `/admin/`) |
   | Requester | New self-registered email or `requester1@campusfix.test` | Mobile app (Requester flow) |
   | Technician | `tech1@campusfix.test` | Mobile app (Technician flow) |
5. **Hardware & Media Prep:**
   - Charge the Android test phone (Realme RMX2020) and verify Wi-Fi / mobile data reaches `https://campusfix-api-bjjo.onrender.com/health/`.
   - Keep a USB data cable connected (optional phone screen mirroring via `scrcpy` or fallback local debug bridge).
   - Keep OpenAPI Swagger UI (`https://campusfix-api-bjjo.onrender.com/api/docs/`) open in a secondary browser tab.
   - Keep a backup full-run recording video ready offline on the presenter laptop.

---

## 2. Step-by-Step Script (8 Minutes Total)

### Step 1: System Introduction & Admin Dashboard Baseline (`0:00 – 1:15`)
- **Rubric Criteria:** Technical Documentation (10%), Deployment & Demonstration (5%), Backend & API (20%)
- **Screen:** Browser on `https://campusfix-api-bjjo.onrender.com/` (already signed in as `admin@campusfix.test`)
- **Actions:**
  1. Point out the HTTPS Render URL and note the **Pending**, **In progress**, **Completed**, and **Average turnaround** KPI cards (note current numbers before our new ticket is submitted).
  2. Briefly switch to the Swagger tab (`/api/docs/`) to show interactive REST documentation and OpenAPI schema.
- **What to Say:**  
  > "CampusFix connects campus requesters and field technicians through our Flutter Android app and gives facility administrators a real-time web portal backed by Django, PostgreSQL on Render, and Backblaze B2 object storage. Currently, our live dashboard shows X pending and Y in-progress requests. Let's walk through a complete maintenance ticket from submission to closure."

### Step 2: Requester Self-Registration & Request Submission with Photos (`1:15 – 3:00`)
- **Rubric Criteria:** Functional Completeness (25%), Flutter App (20%), Backend & API (20%)
- **Screen:** Android Release APK (`LoginScreen` -> `SignupScreen` -> `RequesterHomeScreen` -> `NewRequestScreen`)
- **Actions:**
  1. *(Quick Self-Registration OR Existing Login):* Tap **Create account**, enter a demo student's name and fresh email (or sign in as `requester1@campusfix.test`), and show automatic entry into **My Requests** (note public registration creates `requester` accounts only).
  2. Tap **New request (`+`)**.
  3. Select Category (`Electrical`), Building (`Science`), Room (`Room 101 - Lecture Hall A` loaded dynamically), Priority (`High`), Title (`"Flickering corridor lamp near Lab A"`), and Description.
  4. Attach **1 or 2 photos** (camera or gallery) under **Evidence photos**, then tap **Submit request**.
  5. Show the generated `MR-YYYY-NNNN` reference number and `Submitted` badge on **Request Detail**.
- **What to Say:**  
  > "Any student or staff member can self-register cleanly as a requester, while technician and admin privileges remain strictly admin-managed. Notice selecting Science dynamically loads only Science rooms from the API. When submitted, the backend atomically assigns a yearly reference number and uploads compressed photos straight to Backblaze B2."

### Step 3: Verify Record in Web Request List & Database via Django Admin (`3:00 – 3:45`)
- **Rubric Criteria:** Database Design (10%), Functional Completeness (25%)
- **Screen:** Browser (`/requests/` -> `/admin/maintenance/servicerequest/`)
- **Actions:**
  1. Refresh `/requests/` on the web portal and show the new `MR-YYYY-NNNN` ticket at the top of **Submitted** tab with thumbnail photos.
  2. Switch briefly to `/admin/maintenance/servicerequest/` and open the row to verify real PostgreSQL persistence (`status`, `reference_no`, `created_at`, linked `RequestAttachment`).
- **What to Say:**  
  > "Switching immediately to the web portal—and inspecting the live PostgreSQL table in Django Admin—confirms that the ticket, requester foreign key, and evidence attachment are persisted in production."

### Step 4: Admin Triage — Review & Assign Technician (`3:45 – 4:45`)
- **Rubric Criteria:** Functional Completeness (25%), Backend & API (20%), Database Design (10%)
- **Screen:** Browser (`/requests/<id>/`)
- **Actions:**
  1. Open the ticket detail page (`/requests/<id>/`). Point out the Evidence photo lightbox, timeline, and available action buttons.
  2. Enter a short review note (`"Verified by facilities desk"`) and click **Start review** (`submitted` -> `under_review`).
  3. Select `tech1@campusfix.test` from the **Assign technician** dropdown (point out the displayed open job count), confirm priority (`High`), and click **Assign technician** (`under_review` -> `assigned`).
- **What to Say:**  
  > "The workflow enforces strict linear transitions inside atomic database transactions. After placing the request under review, the administrator views live open-job workloads beside each active technician and assigns Marco Santos (`tech1`)."

### Step 5: Technician Execution — Start, Work Note, Before/After Photos & Complete (`4:45 – 6:30`)
- **Rubric Criteria:** Flutter App (20%), Functional Completeness (25%), Backend & API (20%)
- **Screen:** Android App (`Profile` -> **Sign out**, sign in as `tech1@campusfix.test`)
- **Actions:**
  1. Sign out and sign in as `tech1@campusfix.test`. Show the new ticket in **My Jobs -> Assigned** (or tap the **Alerts** badge first to show the assignment alert).
  2. Open the ticket and tap **Start work** (`assigned` -> `in_progress`).
  3. Tap **Add note**, enter `"Replaced faulty ballast and tested fixture"`, and submit (`WorkLog`).
  4. Tap **Add photo** (`Before`), capture/pick a before photo and upload.
  5. Tap **Mark completed** -> enter completion notes (`"Fixture replaced and tested normally"`) -> attach an **After** photo -> tap **Submit completion**. Show status is now `Completed`.
- **What to Say:**  
  > "The technician mobile shell scopes down strictly to assigned jobs. Action buttons are driven directly by the server's `available_actions` list. Marking a job complete is blocked unless completion notes and at least one After photo exist, guaranteeing visual proof of repair."

### Step 6: Requester Notification, Photo Inspection & Acknowledgment (`6:30 – 7:15`)
- **Rubric Criteria:** Functional Completeness (25%), Flutter App (20%)
- **Screen:** Android App (sign in back as requester)
- **Actions:**
  1. Sign out and sign back in as the requester (`requester1@campusfix.test` or newly registered user).
  2. Point out the red unread badge on **Alerts**. Open **Alerts**, tap the `"Request MR-... completed"` notification (marks read automatically and opens detail).
  3. Scroll to inspect the **Before** and **After** photos and technician work log, then tap **Acknowledge** and confirm to set status to `Closed`.
- **What to Say:**  
  > "The requester receives an immediate notification when work finishes, reviews the Before and After repair photos directly from object storage, and closes the loop by acknowledging resolution."

### Step 7: Updated Dashboard Analytics & Closing Summary (`7:15 – 8:00`)
- **Rubric Criteria:** Functional Completeness (25%), Testing & Quality (10%), Technical Documentation (10%)
- **Screen:** Browser (`/requests/<id>/` -> `/` Dashboard -> `/reports/`)
- **Actions:**
  1. Refresh `/requests/<id>/` to display the complete append-only **Status Timeline** (`Submitted` -> `Under review` -> `Assigned` -> `In progress` -> `Completed` -> `Closed`) and `acknowledged_at` stamp.
  2. Switch to `/` (Dashboard) and `/reports/` to highlight the updated **Completed in range** and **Turnaround** metrics, plus CSV export readiness.
- **What to Say:**  
  > "Every step is captured in our immutable StatusHistory table, and our dashboard KPIs and turnaround calculations reflect the newly closed job immediately. The platform is backed by 121 backend tests, 255 Flutter mobile tests, zero analyzer warnings, and full deployment and API documentation. Thank you—we are ready for questions."

---

## 3. Contingency & Failure Fallbacks

| Failure Scenario | Immediate Recovery Action |
|---|---|
| **Render instance sleeping / 503 on first tap** | Wait 30–45s and refresh `/health/`. If internet fails at venue, switch immediately to Fallback A below. |
| **Fallback A: Venue Wi-Fi / HTTPS blocked or unreachable** | Keep a USB debug APK (`http://127.0.0.1:8000/api/v1`) side-by-side or run local backend on laptop:<br>1. Terminal 1: `cd backend && .\.venv\Scripts\python.exe manage.py runserver`<br>2. Terminal 2: `adb reverse tcp:8000 tcp:8000`<br>3. Use debug APK with server URL set to `http://127.0.0.1:8000/api/v1`. |
| **Fallback B: Phone screen mirroring / hardware glitch** | Present the phone screen directly over USB/hotspot, or play the pre-recorded end-to-end backup video covering Steps 2–7 cleanly without rushing. |
