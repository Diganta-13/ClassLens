# System Architecture & API Contract

## 1. High-Level Architecture & Repo Structure

ClassLens is a monorepo with a single monolithic **FastAPI** backend, one shared relational database (**PostgreSQL** for hosted demo, **SQLite** for local development), two **Flutter (Android)** mobile apps, and one lightweight **HTML/CSS/JS** Classroom Board webpage.

```text
ClassLens/
├── backend/          # FastAPI app, SQLAlchemy models, ML/OCR services, pytest
├── teacher_app/      # Flutter Android app (Teacher)
├── student_app/      # Flutter Android app (Student)
├── board_web/        # Vanilla HTML/CSS/JS Classroom Board webpage
├── docs/             # Project specs, architecture contract, roadmap, progress
├── AGENTS.md         # AI agent rules & coding standards
├── README.md         # Setup & running instructions
└── .env.example      # Environment variable template
```

### Branch & Folder Ownership (`dev` Workflow)
- **Backend (Diganta)**: Owns `backend/` and `docs/PROGRESS.md`.
- **Frontend / UI (Trisha)**: Owns `teacher_app/`, `student_app/`, and `board_web/`.
- **Transport**: HTTPS REST API (`/api/v1/...`) and Secure WebSocket (`WSS /ws/...`).
- **Monolith Rule**: Keep one FastAPI application. Do not split into microservices; run OCR, face detection/recognition, liveness, QR/WebSocket, and Excel export as in-process service modules.

---

## 2. Implemented Baseline (Phases 0, 1, 1.5)

### Backend (`backend/`)
- **Entry Point**: `backend/app/main.py` — FastAPI app (`title=settings.app_name`, `version="0.1.0"`), `lifespan` runs `Base.metadata.create_all(bind=engine)`, `CORSMiddleware` configured from `CORS_ORIGINS`.
- **Config (`backend/app/core/config.py`)**: `Settings` loaded from `.env` via `pydantic-settings`:
  - `APP_NAME` (default `"ClassLens API"`)
  - `ENVIRONMENT` (default `"development"`)
  - `DATABASE_URL` (default `"sqlite:///./classlens_local.db"`)
  - `JWT_SECRET_KEY`, `JWT_ALGORITHM` (default `"HS256"`), `ACCESS_TOKEN_EXPIRE_MINUTES` (default `60`)
  - `QR_SIGNING_KEY`, `CORS_ORIGINS` (default `"*"`)
- **Security (`backend/app/core/security.py`)**:
  - Password hashing via `bcrypt`.
  - JWT access tokens (`PyJWT`) with claims: `sub` (stringified `user_id`), `role` (`"teacher"` or `"student"`), `exp`.
  - Auth header convention: `Authorization: Bearer <token>`.
- **Standard Error Format**: FastAPI default `{"detail": "<message>"}`.

### Flutter Clients (`teacher_app/`, `student_app/`)
- **API Config (`lib/config/api_config.dart`)**:
  - Reads `--dart-define=API_BASE_URL=...` first.
  - Defaults: `http://localhost:8000` (Web & Windows desktop), `http://10.0.2.2:8000` (Android emulator).
- **API Service (`lib/services/api_service.dart`)**:
  - Uses `http.Client` (10s timeout) and `FlutterSecureStorage` (`classlens_jwt_token` in Teacher App, `classlens_student_jwt_token` in Student App).
  - Implements `login(email, password, expectedRole)` -> `POST /api/v1/auth/login`, verifies `role == expectedRole`, saves JWT, calls `GET /api/v1/auth/me`.
  - Implements `getMe()`, `saveToken()`, `getToken()`, `clearToken()`.
- **Screens (`lib/screens/`)**:
  - `login_screen.dart` (`TeacherLoginScreen` / `StudentLoginScreen`): role-restricted sign-in UI.
  - `home_screen.dart` (`TeacherHomeScreen` / `StudentHomeScreen`): authenticated dashboard with logout.

### Classroom Board (`board_web/`)
- `index.html`, `styles.css`, `app.js`: Vanilla HTML/CSS/JS scaffold that checks `GET /health` and displays connection status.

---

## 3. Exact Database Schema (`backend/app/models/models.py`)

| Table | Columns (Name, Type, Constraints, Default) |
| :--- | :--- |
| **`users`** | `user_id` (`Integer`, PK, index), `email` (`String(255)`, UNIQUE, NOT NULL, index), `full_name` (`String(255)`, NOT NULL), `role` (`String(32)`, NOT NULL), `password_hash` (`String(255)`, NOT NULL), `account_status` (`String(32)`, NOT NULL, default `"active"`), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`batches`** | `batch_id` (`Integer`, PK, index), `department` (`String(100)`, NOT NULL), `batch_name` (`String(100)`, NOT NULL), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`). **UNIQUE**: `(department, batch_name)` (`uq_department_batch`) |
| **`students`** | `student_id` (`Integer`, PK, index), `user_id` (`Integer`, FK `users.user_id`, UNIQUE, NULL), `registration_no` (`String(64)`, UNIQUE, NOT NULL, index), `official_name` (`String(255)`, NOT NULL), `batch_id` (`Integer`, FK `batches.batch_id`, NOT NULL, index), `id_photo_path` (`String(512)`, NULL), `verification_status` (`String(32)`, NOT NULL, default `"pending"`), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`batch_imports`** | `import_id` (`Integer`, PK, index), `batch_id` (`Integer`, FK `batches.batch_id`, NOT NULL), `uploaded_by` (`Integer`, FK `users.user_id`, NOT NULL), `file_name` (`String(255)`, NOT NULL), `records_imported` (`Integer`, NOT NULL, default `0`), `status` (`String(32)`, NOT NULL, default `"completed"`), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`courses`** | `course_id` (`Integer`, PK, index), `course_code` (`String(64)`, NOT NULL), `course_name` (`String(255)`, NOT NULL), `teacher_id` (`Integer`, FK `users.user_id`, NOT NULL, index), `batch_id` (`Integer`, FK `batches.batch_id`, NOT NULL, index), `course_start_date` (`Date`, NOT NULL), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`course_roster`** | `roster_id` (`Integer`, PK, index), `course_id` (`Integer`, FK `courses.course_id`, NOT NULL, index), `student_id` (`Integer`, FK `students.student_id`, NOT NULL, index), `enrolled_at` (`DateTime(tz)`, NOT NULL, default `utcnow`), `effective_from` (`Date`, NOT NULL), `status` (`String(32)`, NOT NULL, default `"active"`). **UNIQUE**: `(course_id, student_id)` (`uq_course_student`) |
| **`face_templates`** | `template_id` (`Integer`, PK, index), `student_id` (`Integer`, FK `students.student_id`, UNIQUE, NOT NULL), `embedding_json` (`Text`, NOT NULL), `model_version` (`String(64)`, NOT NULL, default `"inception_resnet_v1_vggface2"`), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`classroom_displays`** | `display_id` (`Integer`, PK, index), `board_identifier` (`String(128)`, UNIQUE, NOT NULL), `teacher_id` (`Integer`, FK `users.user_id`, NOT NULL, index), `is_active` (`Boolean`, NOT NULL, default `True`), `paired_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |
| **`attendance_sessions`** | `session_id` (`Integer`, PK, index), `course_id` (`Integer`, FK `courses.course_id`, NOT NULL, index), `display_id` (`Integer`, FK `classroom_displays.display_id`, NOT NULL), `duration_minutes` (`Integer`, NOT NULL), `qr_refresh_seconds` (`Integer`, NOT NULL), `lifecycle_state` (`String(32)`, NOT NULL, default `"scheduled"`), `started_at` (`DateTime(tz)`, NULL), `ended_at` (`DateTime(tz)`, NULL) |
| **`attendance_records`** | `record_id` (`Integer`, PK, index), `student_id` (`Integer`, FK `students.student_id`, NOT NULL, index), `session_id` (`Integer`, FK `attendance_sessions.session_id`, NOT NULL, index), `status` (`String(32)`, NOT NULL), `verification_metadata` (`Text`, NULL), `updated_at` (`DateTime(tz)`, NOT NULL, default `utcnow`). **UNIQUE**: `(student_id, session_id)` (`uq_student_session`) |
| **`audit_logs`** | `log_id` (`Integer`, PK, index), `record_id` (`Integer`, FK `attendance_records.record_id`, NOT NULL), `edited_by` (`Integer`, FK `users.user_id`, NOT NULL), `old_value` (`String(64)`, NOT NULL), `new_value` (`String(64)`, NOT NULL), `reason` (`Text`, NOT NULL), `created_at` (`DateTime(tz)`, NOT NULL, default `utcnow`) |

---

## 4. Locked REST & WebSocket API Contract (Phases 1–9)

### Phase 1 `[IMPLEMENTED]`
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `GET /health` | `public` | — | `{"status": "ok", "service": "classlens-backend"}` | `200` |
| `POST /api/v1/auth/register` | `public` (teacher blocked if `ENVIRONMENT != "development"`) | `{"email": str, "full_name": str, "password": str, "role": "teacher"\|"student"}` | `{"user_id": int, "email": str, "full_name": str, "role": str, "account_status": str}` | `201`, `403`, `409` |
| `POST /api/v1/auth/login` | `public` | `{"email": str, "password": str}` | `{"access_token": str, "token_type": "bearer", "role": str, "user_id": int, "full_name": str}` | `200`, `401`, `403` |
| `GET /api/v1/auth/me` | `authenticated` | — | `{"user_id": int, "email": str, "full_name": str, "role": str, "account_status": str}` | `200`, `401` |
| `GET /api/v1/auth/teacher-only` | `teacher` | — | `{"status": "ok", "role": "teacher"}` | `200`, `401`, `403` |
| `GET /api/v1/auth/student-only` | `student` | — | `{"status": "ok", "role": "student"}` | `200`, `401`, `403` |

### Phase 2 `[PLANNED - Phase 2]` — Batch PDF Import & Shared Student Database
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/imports/pdf/preview` | `teacher` | `multipart/form-data`: `file` (PDF) | `{"candidates": [{"registration_no": str, "official_name": str, "department": str, "batch_name": str, "id_photo_preview_url": str\|null, "confidence": float, "warnings": list[str], "is_duplicate": bool, "duplicate_source": "pdf"\|"database"\|null}]}` | `200`, `400`, `401`, `403` |
| `POST /api/v1/imports/pdf/confirm` | `teacher` | `{"department": str, "batch_name": str, "duplicate_resolution": "skip"\|"update", "students": [{"registration_no": str, "official_name": str, "id_photo_preview_url": str\|null}]}` | `{"batch_id": int, "created": int, "updated": int, "skipped": int}` | `201`, `400`, `401`, `403` |
| `GET /api/v1/batches` | `teacher` | — | `[{"batch_id": int, "department": str, "batch_name": str, "student_count": int}]` | `200`, `401`, `403` |
| `GET /api/v1/batches/{batch_id}/students` | `teacher` | — | `[{"student_id": int, "registration_no": str, "official_name": str, "id_photo_url": str\|null, "verification_status": str}]` | `200`, `401`, `403`, `404` |
| `POST /api/v1/batches/{batch_id}/students` | `teacher` | `multipart/form-data` or JSON: `official_name` (str), `registration_no` (str), optional `photo` (file) | `{"student_id": int, "registration_no": str, "official_name": str, "id_photo_url": str\|null, "verification_status": str}` | `201`, `400`, `401`, `403`, `404`, `409` |
| `DELETE /api/v1/batches/{batch_id}/students/{student_id}` | `teacher` | — | `{"deleted": true, "student_id": int}` (hard-deletes student, `course_roster`, `face_templates`, and disk `id_photo_path` when no `attendance_records` exist) | `200`, `401`, `403`, `404`, `409` |
| `GET /api/v1/media/previews/{filename}` | `teacher` | — | Binary image (`image/jpeg` or `image/png`) | `200`, `401`, `403`, `404` |
| `GET /api/v1/media/students/{student_id}/id-photo` | `teacher` | — | Binary image (`image/jpeg` or `image/png`) | `200`, `401`, `403`, `404` |

### Phase 3 `[PLANNED - Phase 3]` — Courses & Full Batch Enrollment
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/courses` | `teacher` | `{"course_code": str, "course_name": str, "batch_id": int, "course_start_date": "YYYY-MM-DD"}` | `{"course_id": int, "course_code": str, "course_name": str, "batch_id": int, "course_start_date": str, "enrolled_count": int}` | `201`, `400`, `401`, `403`, `404` |
| `GET /api/v1/courses` | `teacher` | — | `[{"course_id": int, "course_code": str, "course_name": str, "batch_id": int, "course_start_date": str}]` | `200`, `401`, `403` |
| `GET /api/v1/courses/{course_id}/roster` | `teacher` (owner) | — | `[{"student_id": int, "registration_no": str, "official_name": str, "id_photo_url": str\|null, "effective_from": str, "status": str}]` | `200`, `401`, `403`, `404` |
| `POST /api/v1/courses/{course_id}/roster` | `teacher` (owner) | `{"registration_no": str, "effective_from": "YYYY-MM-DD"\|null}` | `{"student_id": int, "registration_no": str, "official_name": str, "id_photo_url": str\|null, "effective_from": str, "status": str}` | `201`, `400`, `401`, `403`, `404`, `409` |
| `PATCH /api/v1/courses/{course_id}/roster/{student_id}` | `teacher` (owner) | `{"status": "active"\|"dropped"}` | `{"student_id": int, "registration_no": str, "official_name": str, "id_photo_url": str\|null, "effective_from": str, "status": str}` | `200`, `400`, `401`, `403`, `404` |
| `GET /api/v1/students/lookup?registration_no=<reg_no>` | `teacher` | Query `registration_no` | `{"student_id": int, "registration_no": str, "official_name": str, "department": str, "batch_name": str, "batch_id": int, "id_photo_url": str\|null, "verification_status": str}` | `200`, `400`, `401`, `403`, `404` |

### Phases 4–5 `[PLANNED - Phases 4–5]` — Identity Check & Live Face Enrollment
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/students/lookup/{registration_no}` | `public` | — | `{"student_id": int, "registration_no": str, "official_name": str, "has_id_photo": bool, "verification_status": str}` | `200`, `404` |
| `POST /api/v1/students/verify-identity` | `public` | `multipart/form-data`: `registration_no`, `frames[]`, `liveness_passed` (bool) | `{"status": "verified"\|"pending_review"\|"rejected", "similarity_score": float\|null, "detail": str}` | `200`, `400`, `404` |
| `POST /api/v1/students/enroll-face` | `student` | `multipart/form-data`: `frames[]` (5–8+ live frames) | `{"enrolled": bool, "selected_frames": int, "model_version": str}` | `200`, `400`, `401`, `403` |

### Phases 6–7 `[PLANNED - Phases 6–7]` — Board Pairing, Sessions & Dynamic QR
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/displays/pairing-code` | `public` (board) | `{"board_identifier": str}` | `{"pairing_code": str, "expires_in_seconds": int}` | `200` |
| `POST /api/v1/displays/pair` | `teacher` | `{"pairing_code": str}` | `{"display_id": int, "board_identifier": str, "paired_at": str}` | `200`, `400`, `401`, `403`, `404` |
| `GET /api/v1/displays` | `teacher` | — | `[{"display_id": int, "board_identifier": str, "is_active": bool, "paired_at": str}]` | `200`, `401`, `403` |
| `POST /api/v1/sessions` | `teacher` (owner) | `{"course_id": int, "display_id": int, "duration_minutes": int, "qr_refresh_seconds": int}` | `{"session_id": int, "lifecycle_state": str, "started_at": str\|null}` | `201`, `400`, `401`, `403`, `409` |
| `POST /api/v1/sessions/{session_id}/start` | `teacher` (owner) | — | `{"session_id": int, "lifecycle_state": "active", "started_at": str}` | `200`, `401`, `403`, `404`, `409` |
| `POST /api/v1/sessions/{session_id}/close` | `teacher` (owner) | — | `{"session_id": int, "lifecycle_state": "closed"}` | `200`, `401`, `403`, `404` |
| `POST /api/v1/sessions/{session_id}/finalize` | `teacher` (owner) | — | `{"session_id": int, "lifecycle_state": "finalized", "absent_marked": int}` | `200`, `400`, `401`, `403`, `404`, `409` |
| `POST /api/v1/sessions/{session_id}/cancel` | `teacher` (owner) | — | `{"session_id": int, "lifecycle_state": "cancelled"}` | `200`, `401`, `403`, `404` |
| `WS /ws/board/{display_id}` | `public` (board) | — | Server pushes JSON: `{"event": "qr_rotate"\|"session_ended"\|"idle", "session_id": int\|null, "qr_token": str\|null, "expires_at": str\|null}` | `101` |

### Phases 8–9 `[PLANNED - Phases 8–9]` — Attendance, Review & Excel Export
| Method & Path | Role | Request | Response (`200`/`201`) | Status Codes |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/attendance/scan` | `student` | `{"qr_token": str}` | `{"attempt_id": str, "session_id": int, "grace_expires_at": str}` | `200`, `400`, `401`, `403`, `409` |
| `POST /api/v1/attendance/submit` | `student` | `multipart/form-data`: `attempt_id`, `frames[]`, `liveness_passed` (bool) | `{"record_id": int, "status": "Present"\|"Pending Review", "similarity_score": float\|null}` | `200`, `400`, `401`, `403`, `409` |
| `PATCH /api/v1/attendance/{record_id}` | `teacher` (owner) | `{"status": "Present"\|"Absent", "reason": str}` | `{"record_id": int, "status": str, "audit_log_id": int}` | `200`, `400`, `401`, `403`, `404` |
| `GET /api/v1/reports/student/me` | `student` | — | `[{"course_id": int, "course_code": str, "course_name": str, "present_count": int, "total_finalized": int, "attendance_percentage": float, "sessions": [{"date": str, "status": str}]}]` | `200`, `401`, `403` |
| `GET /api/v1/courses/{course_id}/export/excel` | `teacher` (owner) | — | Binary `.xlsx` (`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`) | `200`, `400`, `401`, `403`, `404` |

---

## 5. Security, Media Storage & Hosting Rules
- Check role and resource ownership on every protected API: students can only read their own course-wise attendance; teachers can only manage their assigned courses and paired boards.
- Store password hashes (`bcrypt`), never plain-text passwords.
- Store DB credentials, JWT secrets, and QR signing keys in environment variables (never in Git).
- Restrict biometric/ID-photo media endpoints to authenticated teachers; avoid retaining unnecessary raw camera frames/video.
- Host FastAPI on a Python/PyTorch-capable host (not static-only); use HTTPS and WSS across all clients.
