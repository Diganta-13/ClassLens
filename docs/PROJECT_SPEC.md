# Project Specification

Source: `docs/ClassLens_Implementation_Guide.pdf`

## 1. Roles & Permissions
| Role | Responsibilities |
| :--- | :--- |
| **Teacher** | Import/review batch PDF; add missing student; create course; select Department & Batch; pair board; control QR timing; review/finalize attendance; correct records with reason; download Excel. |
| **Student** | Claim existing imported record; pass ID-photo/live-face comparison & liveness; complete face enrollment; scan QR; view only personal attendance (organized course-wise; cannot view other students' records or edit/delete/modify attendance). |
| **Board Display** | Pair with a teacher account; show only the session assigned by backend; refresh QR per teacher settings. |

## 2. Functional Requirements

### 2.1 Batch PDF Import & Shared Student Database
- One-time import per batch using a parser tailored to the official ID-card layout.
- Extract: `Registration Number` (unique), `Student Name`, `Department`, `Session / Batch`, and `ID-card portrait` (if usable). Avoid collecting unrelated fields (e.g., blood group).
- Show preview with extracted fields, cropped photo, and low-confidence warnings for teacher correction before saving.
- Other teachers selecting the same Department and Batch retrieve existing records without re-uploading.
- **Manual Student Addition**: Teachers can manually add missing students using `Student Name`, `Registration Number`, `Department`, and `Batch`. ID-card upload is optional, not mandatory. Do not invent an ID photograph or treat an unverified identity as verified.

### 2.2 Course Creation & Full Batch Enrollment (Option A)
- Teacher creates a course with: `Course Code`, `Course Name`, `Department`, `Batch`, `Course Start Date`.
- All verified students in the selected batch are automatically added to `Course_Roster` at course creation.
- Students who never install/open the Student App still appear in `Course_Roster` and the Excel report.
- **Late-added student rule**: Students added to a batch after a course starts are auto-added to linked active courses and marked `Absent` for earlier finalized sessions (no late-joining exemption).
- Only actual held and finalized sessions count; cancelled sessions and non-class calendar days are excluded.

### 2.3 Student Authenticity & Live Face Enrollment
- **Account Verification**: Registration Number is a lookup key, not identity proof. Student enters Registration Number -> live front-camera capture + basic liveness -> compared against ID-card portrait.
  - High-confidence match + liveness pass -> auto-verified.
  - Borderline match / poor ID photo / uncertain OCR -> `Teacher Review`.
  - Clear mismatch / failed liveness -> reject with retry limit.
  - **Students without ID-card photographs** (e.g., manually added without optional ID-card upload): bypass ID-photo comparison and must follow `Teacher Review` / manual verification before being treated as verified.
- **Live Face Enrollment**: After verification, capture a short live stream with movement prompts (blink, head turn). Score frames for face size, blur, brightness, pose, and occlusion; select 5–8 good, sufficiently different frames; generate and store 512-dim `InceptionResnetV1` template.

### 2.4 Classroom Board Pairing & Dynamic QR
- **One-time pairing**: Board displays temporary pairing QR/code -> Teacher scans via Teacher App -> Backend links teacher account to board. Reusable across courses; one active session per board at a time.
- **Dynamic QR**: Teacher configures attendance duration and QR refresh interval (not hardcoded). QR contains an opaque, signed, short-lived token + session reference (never student PII or face data).

### 2.5 Attendance Workflow & Finalization
- **Sequence**: Student scans QR -> Backend validates token signature, expiry, active session, and `Course_Roster` membership -> creates verification attempt -> student completes live face match (1:1) + liveness -> `Present` candidate (if pass) or `Pending Review` (if uncertain).
- **Statuses**: `Present`, `Pending Review`, `Absent`, `Cancelled`.
- **Session Lifecycle**: `Scheduled` -> `Active` -> `Closed to new scans` -> `Teacher Review` -> `Finalized` (or `Cancelled`).
- **Finalization Rules**: Unresolved `Pending Review` records block finalization. On finalization, all roster students without accepted attendance become `Absent`. Teacher edits require a reason and write to `Audit_Logs`.

### 2.6 Excel Report Format
- Generated via Pandas + OpenPyXL.
- Heading: Course Code, Course Name, Department, Batch, export date.
- Columns: `Registration No.`, `Student Name`, one column per finalized class date (include time/session number if multiple classes on one date), and `Attendance %` as the final column.
- Cells: `P` (Present) or `A` (Absent). Cancelled sessions excluded.
- Formula: `Attendance % = (Present sessions / Total finalized sessions) * 100`.

## 3. Edge Cases
- **Duplicate Registration Number / Re-uploaded PDF**: `UNIQUE` constraint; detect existing batch/records and show review/update choice instead of duplicating or silently overwriting.
- **Two teachers import same batch**: Database transaction + uniqueness check.
- **QR rotates during face check**: Validated scan creates a short-lived attempt with a limited completion grace period.
- **QR expires / Session ended**: Reject new scans; allow only previously validated attempts within grace period.
- **Board Wi-Fi disconnects**: Show offline/expired state; reconnect and fetch current session. Never treat an old QR as valid.
- **Two teachers start on same board**: Backend lock permits only one active session per board.
- **Repeated scan**: `UNIQUE(student_id, session_id)` constraint + idempotent handling returning existing status.
- **Camera permission denied**: Show permission instructions, retry, or teacher manual fallback.

## 4. Out of Scope
- Separate Admin Web Panel, iOS app, CCTV attendance, ERP integration, multi-institution management.
- Training a new CNN from scratch, microservices, complex cloud infrastructure, advanced analytics.
- Production-grade anti-spoofing guarantees or offline attendance synchronization.
