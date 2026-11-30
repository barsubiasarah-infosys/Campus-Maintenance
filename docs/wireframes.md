# CampusFix Screen Wireframes and Screenshot Index

Each entry below documents the purpose of every web dashboard page and mobile application screen along with its corresponding screenshot path inside `docs/images/`. Captures marked **screenshot to add** should be saved using the exact filename shown.

---

## Web Administration Portal (Django Dashboard)

| Page | Route | Purpose | Screenshot |
|---|---|---|---|
| **Admin Sign-In** | `/login/` | Authenticates administrator accounts with email/password session login and brute-force lockout protection. | `screenshot to add` — `docs/images/web-login.png` |
| **Dashboard Overview** | `/` | Displays live backlog KPIs, date-range metrics, Chart.js trend/category charts, technician workload, and recent/oldest requests. | `screenshot to add` — `docs/images/web-dashboard.png` |
| **Service Requests List** | `/requests/` | Provides status tabs, multi-criteria filtering, search, priority/date sorting, pagination, and sanitized CSV export. | `screenshot to add` — `docs/images/web-requests.png` |
| **Service Request Detail** | `/requests/<id>/` | Displays full ticket details, grouped Evidence/Before/After photo gallery with lightbox, work logs, audit timeline, and triage action forms. | `screenshot to add` — `docs/images/web-request-detail.png` |
| **Technician Workload** | `/technicians/` | Summarizes active technicians' open assigned/in-progress jobs, monthly completions, and turnaround averages. | `screenshot to add` — `docs/images/web-technicians.png` |
| **Reports & Analytics** | `/reports/` | Presents selectable period KPIs, turnaround average/median cards, category and building Chart.js breakdowns, status summary, and full CSV report export. | `screenshot to add` — `docs/images/web-reports.png` |
| **Master Data Management** | `/master-data/` | Manages campus buildings, rooms (filtered by building), and maintenance categories with create/edit forms and active/inactive toggles. | `screenshot to add` — `docs/images/web-master-data.png` |
| **User Accounts Management** | `/users/` | Lists all campus users with search/role/active filters plus create, edit, activate/deactivate, and temporary password controls. | `screenshot to add` — `docs/images/web-users.png` |

---

## Mobile Application (Flutter Android)

| Screen | Route | Purpose | Screenshot |
|---|---|---|---|
| **Mobile Sign-In** | `/login` | Signs in requesters and technicians using email/password token authentication (with debug-only server URL configuration). | `screenshot to add` — `docs/images/mobile-login.png` |
| **Requester Registration** | `/signup` | Allows students and staff to self-register as active requester accounts and enter the app automatically. | `screenshot to add` — `docs/images/mobile-signup.png` |
| **My Requests (Requester Home)** | `/requester/requests` | Lists the requester's submitted tickets with status filter chips, pull-to-refresh, infinite pagination, and the New request button. | `screenshot to add` — `docs/images/mobile-requests.png` |
| **New Service Request** | `/requests/new` | Collects category, building, dynamic room lookup, priority, title, description, and up to 5 evidence photos with per-photo retry support. | `screenshot to add` — `docs/images/mobile-new-request.png` |
| **Request Detail (Shared)** | `/requests/:id` | Shows ticket metadata, categorized photo galleries, technician work logs, status timeline, and role-specific action buttons (`Edit`, `Add photo`, `Start work`, `Add note`, `Mark completed`, `Acknowledge`). | `screenshot to add` — `docs/images/mobile-request-detail.png` |
| **My Jobs (Technician Home)** | `/technician/jobs` | Organizes assigned field work into Assigned, In progress, and Done (`completed` + `closed`) tabs with requester and relative-age details. | `screenshot to add` — `docs/images/mobile-jobs.png` |
| **Complete Job** | *(modal push from Request Detail)* | Captures required technician completion notes and mandatory after-repair photo uploads to mark a job completed. | `screenshot to add` — `docs/images/mobile-complete-job.png` |
| **Alerts (Notifications)** | `/requester/alerts` / `/technician/alerts` | Displays unread badges and chronological alerts, supporting single-item mark-read navigation and mark-all-read actions. | `screenshot to add` — `docs/images/mobile-alerts.png` |
| **Profile & Account** | `/requester/profile` / `/technician/profile` | Allows editing name, phone, and department, changing password with token rotation, and confirmed sign-out. | `screenshot to add` — `docs/images/mobile-profile.png` |
