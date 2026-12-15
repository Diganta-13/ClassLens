# System Architecture

## 1. High-Level Flow
1. **Clients**: Teacher Flutter App (Android), Student Flutter App (Android), Classroom Board Webpage (Android browser).
2. **Transport**: HTTPS REST API + Secure WebSocket (WSS).
3. **Backend**: Single monolithic **FastAPI** application (no microservices).
4. **Services (in-process)**: Auth, OCR/PDF import, face detection/matching, liveness, QR/session management, attendance, and Excel export.
5. **Database**: One shared **PostgreSQL** database for hosted demo (**SQLite** for local development) via **SQLAlchemy**.

## 2. Technology Stack
| Layer | Technology | Purpose |
| :--- | :--- | :--- |
| Teacher / Student Apps | Flutter (Android) | Mobile UI, camera, QR scanner, course & attendance flows |
| Classroom Board | HTML, CSS, JavaScript | Hosted webpage displaying rotating QR |
| Backend | Python + FastAPI | Auth, OCR, course logic, QR validation, AI & reports |
| Database & ORM | PostgreSQL / SQLite + SQLAlchemy | Shared relational persistence & transactions |
| Face Detection | MTCNN (`facenet-pytorch`) | Face detection and alignment |
| Face Recognition | Pretrained `InceptionResnetV1` (VGGFace2) | 512-dimensional face embeddings |
| Image Processing | OpenCV + PyTorch | Quality scoring, cropping, embedding pipeline |
| Basic Liveness | MediaPipe Face Mesh | Blink / head-turn live movement checks |
| PDF Import | PyMuPDF + Tesseract / PaddleOCR | Card region parsing, text OCR, portrait cropping |
| QR & Live Updates | Python QR + WebSocket | Short-lived signed QR tokens & board updates |
| Excel Export | Pandas + OpenPyXL | Date-wise attendance workbook |

## 3. Minimum Database Schema
- `Users`: Teacher/student login, role, password hash, account status.
- `Batches`: Department and batch/session.
- `Students`: `student_id`, `registration_no` (UNIQUE), `official_name`, `batch_id`, `id_photo`, `verification_status`.
- `Batch_Imports`: PDF import history, uploader, timestamp, result.
- `Courses`: `course_id`, `course_code`, `teacher_id`, `batch_id`, `course_start_date`.
- `Course_Roster`: `course_id`, `student_id`, `enrolled_at`, `effective_from`, `status`; `UNIQUE(course_id, student_id)`.
- `Face_Templates`: Verified student's 512-dim face embedding and model version.
- `Classroom_Displays`: Board identifier and teacher-board pairing.
- `Attendance_Sessions`: Course, board, start/end, duration, QR interval, lifecycle state.
- `Attendance_Records`: `student_id`, `session_id`, status, verification metadata; `UNIQUE(student_id, session_id)`.
- `Audit_Logs`: Teacher edits, old/new value, reason, timestamp.

## 4. API Groups
- **Authentication**: Teacher login, student registration request, token refresh.
- **Imports**: Upload PDF, parse preview, edit extraction, confirm import.
- **Students**: Lookup registration, retrieve batch list, add missing student, verify account.
- **Courses**: Create course, select batch, create full roster.
- **Displays**: Create pairing code, pair board, list paired boards.
- **Sessions**: Start, close, finalize, or cancel session; configure QR timing.
- **Attendance**: Validate QR, create attempt, submit face result, review/edit record.
- **Reports**: Download course Excel, retrieve student's own attendance.

## 5. Security & Hosting
- Enforce role and ownership checks on every protected endpoint.
- Store password hashes only; store DB credentials, JWT secrets, and QR signing keys in environment variables.
- Host FastAPI on a Python/PyTorch-capable host (not static-only); test model memory and inference speed early.
- Use HTTPS and WSS across all clients.
