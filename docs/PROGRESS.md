# Project Progress

**Current Phase**: Phase 1.5 — Mobile App & Backend Integration (Complete)  
**Next Phase**: Phase 2 — PDF Import (PyMuPDF + OCR, card crop, preview, duplicate check)

## Phase Status
| Phase | Status | Notes |
| :--- | :--- | :--- |
| 0. Documentation & Structure | `Done` | Created `AGENTS.md`, `README.md`, `.gitignore`, and `docs/` specs |
| 1. Setup | `Done` | FastAPI skeleton, 11 SQLAlchemy models, JWT auth & RBAC, health check, `board_web/`, `teacher_app/`, `student_app/`, `.env.example`, `README.md` |
| 1.5. Mobile & Backend Integration | `Done` | Teacher & Student login/dashboards, `http` + `flutter_secure_storage` `ApiService`, role-restricted login, production teacher-registration guard |
| 2. PDF Import | `Not Started` | PyMuPDF + OCR, card crop, preview, duplicate check |
| 3. Course Roster | `Not Started` | Course creation + Full Batch Enrollment |
| 4. Identity Check | `Not Started` | Registration lookup, liveness, ID-photo comparison |
| 5. Face Enrollment | `Not Started` | Live stream quality scoring, 5–8 frames, template storage |
| 6. Board Pairing | `Not Started` | Board webpage, pairing QR/code |
| 7. Dynamic QR | `Not Started` | WebSocket rotating QR, configurable timing |
| 8. Attendance | `Not Started` | Scan, 1:1 face match, review, finalization, audit logs |
| 9. Excel | `Not Started` | Pandas + OpenPyXL date-wise export |
| 10. Hosting & Demo | `Not Started` | Deploy backend/DB/board, build APKs, E2E test |
