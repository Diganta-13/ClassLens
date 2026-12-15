# ClassLens

**Dynamic QR-Based Attendance Management System Using CNN Face Verification and Live Liveness Checks**

Course: CSE-350 | Sylhet Engineering College, Department of CSE
Team: Diganta Halder (Roll 56), Dipto Roy (Roll 15), Trisha Chakroborty (Roll 33)

## Overview
ClassLens replaces manual classroom roll-call with a teacher-controlled attendance workflow:
1. **Teacher App (Flutter Android)**: Imports batch student PDFs, creates courses (Full Batch Enrollment), pairs classroom boards, controls session duration & QR refresh intervals, reviews uncertain cases, finalizes sessions, and exports date-wise Excel registers.
2. **Classroom Board (HTML/CSS/JS)**: Pairs once per teacher account and displays a rotating, signed, short-lived QR code via WebSocket.
3. **Student App (Flutter Android)**: Verifies identity against imported ID-card portraits, completes live face enrollment (5–8 quality-selected frames), scans rotating QR codes, passes 1:1 CNN face verification + basic liveness, and views personal attendance history.
4. **Backend (FastAPI + SQLAlchemy)**: Single monolithic backend handling auth, OCR, face detection/recognition, liveness, QR/WebSocket session management, attendance finalization, and Excel generation.

## Documentation
- [AGENTS.md](AGENTS.md) — AI agent rules, coding standards, and constraints
- [docs/PROJECT_SPEC.md](docs/PROJECT_SPEC.md) — Functional requirements, roles, edge cases, and acceptance criteria
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — System architecture, tech stack, DB schema, and API groups
- [docs/ROADMAP.md](docs/ROADMAP.md) — 10-phase development order, 10-week schedule, and team responsibilities
- [docs/DECISIONS.md](docs/DECISIONS.md) — Approved architectural decisions and unresolved items
- [docs/PROGRESS.md](docs/PROGRESS.md) — Live phase and task tracking

## Setup & Running (Phase 1)

### 1. Environment
Copy `.env.example` to `.env` and update secrets before running in production.

### 2. Backend (FastAPI)
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
Run tests:
```powershell
cd backend
.\.venv\Scripts\python.exe -m pytest -v
```

### 3. Classroom Board (`board_web/`)
Serve `board_web/` over HTTP/HTTPS (e.g. `python -m http.server 8080` inside `board_web/`).

### 4. Flutter Apps (`teacher_app/` & `student_app/`)
```powershell
cd teacher_app
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```
```powershell
cd student_app
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```
