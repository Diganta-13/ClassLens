# Project Progress

> **Tracking Rule**: A phase is marked `Done` in **Phase Status** ONLY after **both** Backend and Frontend PRs are merged into `dev`, end-to-end tested together, and merged into `main`.  
> **Ownership**: Only **Diganta** updates `docs/PROGRESS.md` to avoid merge conflicts. **Trisha** summarizes her completed UI/client work in her PR description.

**Current Phase**: Phase 1.5 — Mobile App & Backend Integration (Complete)  
**Next Phase**: Phase 2 — PDF Import (PyMuPDF + OCR, card crop, preview, duplicate check)

## Phase Status

| Phase | Backend (Diganta) | Frontend / UI (Trisha) | Phase Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| 0. Documentation & Structure | `Done` | `Done` | `Done` | `AGENTS.md`, `README.md`, `.gitignore`, and `docs/` specs |
| 1. Setup | `Done` | `Done` | `Done` | FastAPI skeleton, 11 SQLAlchemy models, JWT auth & RBAC, health check, `board_web/`, `teacher_app/`, `student_app/` |
| 1.5. Mobile & Backend Integration | `Done` | `Done` | `Done` | Teacher & Student login/dashboards, `ApiService`, role-restricted login, production teacher-registration guard |
| 2. PDF Import | `Not Started` | `Not Started` | `Not Started` | PyMuPDF + OCR, card crop, preview, duplicate check |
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
