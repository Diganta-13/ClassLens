# Project Progress

> **Tracking Rule**: A phase is marked `Done` in **Phase Status** ONLY after **both** Backend and Frontend PRs are merged into `dev`, end-to-end tested together, and merged into `main`.  
> **Ownership**: Only **Diganta** updates `docs/PROGRESS.md` to avoid merge conflicts. **Trisha** summarizes her completed UI/client work in her PR description.

**Current Phase**: Phase 2 — PDF Import (Backend Done on `dev`, Frontend Pending)  
**Next Phase**: Phase 2 Frontend / E2E, then Phase 3 — Course Roster

## Phase Status

| Phase | Backend (Diganta) | Frontend / UI (Trisha) | Phase Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| 0. Documentation & Structure | `Done` | `Done` | `Done` | `AGENTS.md`, `README.md`, `.gitignore`, and `docs/` specs |
| 1. Setup | `Done` | `Done` | `Done` | FastAPI skeleton, 11 SQLAlchemy models, JWT auth & RBAC, health check, `board_web/`, `teacher_app/`, `student_app/` |
| 1.5. Mobile & Backend Integration | `Done` | `Done` | `Done` | Teacher & Student login/dashboards, `ApiService`, role-restricted login, production teacher-registration guard |
| 2. PDF Import | `Done (dev)` | `Not Started` | `In Progress` | PyMuPDF + OCR, card crop, preview, duplicate check |
| 3. Course Roster | `Not Started` | `Not Started` | `Not Started` | Course creation + Full Batch Enrollment |
| 4. Identity Check | `Not Started` | `Not Started` | `Not Started` | Registration lookup, liveness, ID-photo comparison |
| 5. Face Enrollment | `Not Started` | `Not Started` | `Not Started` | Live stream quality scoring, 5–8 frames, template storage |
| 6. Board Pairing | `Not Started` | `Not Started` | `Not Started` | Board webpage, pairing QR/code |
| 7. Dynamic QR | `Not Started` | `Not Started` | `Not Started` | WebSocket rotating QR, configurable timing |
| 8. Attendance | `Not Started` | `Not Started` | `Not Started` | Scan, 1:1 face match, review, finalization, audit logs |
| 9. Excel | `Not Started` | `Not Started` | `Not Started` | Pandas + OpenPyXL date-wise export |
| 10. Hosting & Demo | `Not Started` | `Not Started` | `Not Started` | Deploy backend/DB/board, build APKs, E2E test |

## Individual Progress Log
- **Phases 0, 1, 1.5**: Completed baseline backend, Flutter apps, `board_web/`, and contract-grade `docs/ARCHITECTURE.md`.
- **Phase 2 Backend (Diganta)**: Implemented `backend/app/services/pdf_import_service.py`, `backend/app/schemas/imports.py`, and `backend/app/api/routes/imports.py` (`POST /api/v1/imports/pdf/preview`, `POST /api/v1/imports/pdf/confirm`, `GET /api/v1/batches`, `GET /api/v1/batches/{batch_id}/students`, `POST /api/v1/batches/{batch_id}/students`, and teacher-only `/api/v1/media/...` routes). `pytest -v`: 4 passed.
