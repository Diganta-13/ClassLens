# AGENTS.md

Operational rules for AI coding agents working on **ClassLens** (CSE-350, Sylhet Engineering College).

## 1. Project Scope & Freeze Rule
- **Scope**: Teacher Flutter Android App, Student Flutter Android App, Android Classroom Board Webpage (HTML/CSS/JS), one FastAPI backend, and one shared database (PostgreSQL for hosted demo, SQLite for local dev).
- **Freeze Rule**: Do not add optional features outside `docs/PROJECT_SPEC.md` and `docs/ROADMAP.md` unless required to pass an acceptance check in `docs/ClassLens_Implementation_Guide.pdf`.
- **Single Backend**: Keep one FastAPI application. Do not split into microservices. Run face processing and OCR as modules/services within the same FastAPI app.

## 2. Technology Stack
- **Mobile Apps**: Flutter (Android)
- **Classroom Board**: HTML, CSS, JavaScript (hosted over HTTPS)
- **Backend**: Python + FastAPI
- **Database & ORM**: PostgreSQL (hosted) / SQLite (local), SQLAlchemy
- **Face Detection**: MTCNN (`facenet-pytorch`)
- **Face Recognition**: Pretrained `InceptionResnetV1` (VGGFace2 weights, 512-dim embeddings)
- **Image Processing & Liveness**: OpenCV, PyTorch, MediaPipe Face Mesh (blink/head-turn)
- **PDF Import & OCR**: PyMuPDF + Tesseract / PaddleOCR
- **QR & Live Updates**: Python QR generation + WebSocket
- **Excel Export**: Pandas + OpenPyXL

## 3. Coding Standards
- **Python (Backend)**:
  - Use type hints, Pydantic schemas for request/response validation, and SQLAlchemy transactions for multi-step writes.
  - Keep endpoints thin; place business logic, ML inference, and OCR in dedicated service modules.
  - Never hardcode secrets, DB credentials, JWT keys, or QR signing keys; load from environment variables.
- **Flutter (Teacher & Student Apps)**:
  - Separate UI screens, state management, and API/WebSocket client services.
  - Configure backend HTTPS/WSS base URLs via environment/config, not hardcoded localhost.
- **Board Webpage**:
  - Keep lightweight (vanilla HTML/CSS/JS), handle WebSocket disconnects gracefully, and never treat an expired QR as valid.

## 4. Database & API Conventions
- Enforce `UNIQUE` constraints on `Students.registration_no`, `Course_Roster(course_id, student_id)`, and `Attendance_Records(student_id, session_id)`.
- Check role and resource ownership on every protected endpoint:
  - Students can only read their own attendance (organized course-wise), cannot view other students' records, and cannot edit, delete, or modify attendance records.
  - Teachers can only manage their assigned courses and paired boards.
- Store password hashes, never plain-text passwords.
- Teacher attendance edits require a `reason` and must write to `Audit_Logs`.
- Use idempotent request handling for repeated QR scans.

## 5. AI/ML, Face Recognition & Biometric Privacy Rules
- **Two Separate Purposes**:
  - `ID-card portrait`: Initial student identity comparison only.
  - `Live enrollment frames & template`: Attendance-time 1:1 face verification.
- **Enrollment**: Capture a short live stream, score frames (size, blur, brightness, pose, occlusion), and select 5–8 good, sufficiently different frames. Do not blindly save the first 5–8 frames.
- **Verification**: Calibrate matching thresholds using genuine and different-person test samples; do not guess thresholds.
- **Uncertain Cases**: Send borderline matches or uncertain liveness to `Pending Review` for Teacher Review; never auto-mark `Absent`.
- **Privacy**: Use consented, authorized ID-card data. Restrict biometric access, use HTTPS/WSS, avoid retaining unnecessary raw camera frames/video, and provide manual teacher fallback.

## 6. Testing & Verification
- Verify each phase against its "Done when" criteria in `docs/ROADMAP.md`.
- Test edge cases: duplicate registration numbers, re-uploaded PDFs, expired/rotated QR, grace period, board disconnect, concurrent board sessions, and unresolved `Pending Review` blocking finalization.
- Calibrate and test face matching thresholds before finalizing attendance logic.

## 7. Git Workflow
- Never commit `.env`, secrets, database files (`*.db`, `*.sqlite`), raw student photos, or large model weights.
- Keep commits atomic and scoped to a single task or phase.
- Do not force-push or rewrite shared history on `main`.
