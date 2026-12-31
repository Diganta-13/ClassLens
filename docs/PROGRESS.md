# Project Progress

> **Tracking Rule**: A phase is marked `Done` in **Phase Status** ONLY after **both** Backend and Frontend PRs are merged into `dev`, end-to-end tested together, and merged into `main`.  
> **Ownership**: Only **Diganta** updates `docs/PROGRESS.md` to avoid merge conflicts. **Trisha** summarizes her completed UI/client work in her PR description.

**Current Phase**: Phase 5 — Face Enrollment (Complete)  
**Next Phase**: Phase 6 — Board Pairing (Board webpage, pairing QR/code)

## Phase Status

| Phase | Backend (Diganta) | Frontend / UI (Trisha) | Phase Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| 0. Documentation & Structure | `Done` | `Done` | `Done` | `AGENTS.md`, `README.md`, `.gitignore`, and `docs/` specs |
| 1. Setup | `Done` | `Done` | `Done` | FastAPI skeleton, 11 SQLAlchemy models, JWT auth & RBAC, health check, `board_web/`, `teacher_app/`, `student_app/` |
| 1.5. Mobile & Backend Integration | `Done` | `Done` | `Done` | Teacher & Student login/dashboards, `ApiService`, role-restricted login, production teacher-registration guard |
| 2. PDF Import | `Done` | `Done` | `Done` | PyMuPDF + OCR, card crop, preview, duplicate check |
| 3. Course Roster | `Done` | `Done` | `Done` | Course creation + Full Batch Enrollment |
| 4. Identity Check | `Done` | `Done` | `Done` | Registration lookup, liveness, ID-photo comparison |
| 5. Face Enrollment | `Done` | `Done` | `Done` | Live stream quality scoring, 5–8 frames, template storage |
| 6. Board Pairing | `Not Started` | `Not Started` | `Not Started` | Board webpage, pairing QR/code |
| 7. Dynamic QR | `Not Started` | `Not Started` | `Not Started` | WebSocket rotating QR, configurable timing |
| 8. Attendance | `Not Started` | `Not Started` | `Not Started` | Scan, 1:1 face match, review, finalization, audit logs |
| 9. Excel | `Not Started` | `Not Started` | `Not Started` | Pandas + OpenPyXL date-wise export |
| 10. Hosting & Demo | `Not Started` | `Not Started` | `Not Started` | Deploy backend/DB/board, build APKs, E2E test |

## Individual Progress Log
- **Phases 0, 1, 1.5**: Completed baseline backend, Flutter apps, `board_web/`, and contract-grade `docs/ARCHITECTURE.md`.
- **Phase 2 Backend (Diganta)**: Implemented `backend/app/services/pdf_import_service.py`, `backend/app/schemas/imports.py`, and `backend/app/api/routes/imports.py` (`POST /api/v1/imports/pdf/preview`, `POST /api/v1/imports/pdf/confirm`, `GET /api/v1/batches`, `GET /api/v1/batches/{batch_id}/students`, `POST /api/v1/batches/{batch_id}/students`, and teacher-only `/api/v1/media/...` routes). `pytest -v`: 4 passed.
- **Phase 2 E2E Verification**: Backend PR #2 merged into `dev`; Tesseract v5.5.6 + SEC 3×3 grid OCR parser verified (extracts 46 student cards, skips back-side card on page 6), portrait top-crop tightened to exclude `STUDENT ID` badge. Frontend PR #1 (`teacher_app/`) merged into `dev` (`flutter analyze`: 0 issues, `flutter test`: 20/20 passed). Live E2E tested on Pixel 7 with real 6-page SEC batch ID-card PDF (`CSE — 2022-23`); students default to `Pending` until Phases 4–5 identity check & face enrollment.
- **Phase 3 Backend (Diganta)**: Implemented `backend/app/schemas/courses.py`, `backend/app/services/course_service.py`, and `backend/app/api/routes/courses.py` (`POST /api/v1/courses`, `GET /api/v1/courses`, `GET /api/v1/courses/{course_id}/roster`). Full Batch Enrollment creates `course_roster` rows transactionally (`effective_from = course_start_date`, `status = "active"`), and late-added students via `POST /api/v1/batches/{batch_id}/students` or `POST /api/v1/imports/pdf/confirm` auto-enroll in existing batch courses without duplicates. `pytest -v`: 5 passed.
- **Phase 3.5 (Backlog Enrollment & Safe Batch Delete)**: Added `POST /api/v1/courses/{course_id}/roster`, `PATCH /api/v1/courses/{course_id}/roster/{student_id}`, and `DELETE /api/v1/batches/{batch_id}/students/{student_id}` (`409 Conflict` if student has attendance history) with matching Teacher App UI (`Add Backlog` FAB, `Drop/Restore` menu, `Delete` button with confirmation dialog).
- **Phase 3 Complete (E2E & Polish)**: Frontend PR #5 merged into `dev`. Added `id_photo_url` to `CourseRosterStudent`, `GET /api/v1/students/lookup?registration_no=...` shared-DB cross-batch lookup, authenticated roster portrait thumbnails, and live lookup preview inside the `Add Backlog` dialog. Verified E2E (`CSE-350`, 46 auto-enrolled students from `CSE — 2022-23`, Add Backlog preview, Drop/Restore, Safe Delete).
- **Phase 4 Backend (Diganta)**: Implemented `backend/app/services/face_service.py` (injectable `FaceEngine`, lazy `FacenetPyTorchEngine`, Pillow/NumPy `evaluate_frame_quality` and `cosine_similarity`), `backend/app/schemas/identity.py`, and `backend/app/api/routes/identity.py` (`GET /api/v1/students/lookup/{registration_no}`, `POST /api/v1/students/verify-identity`). Provisional thresholds: `FACE_VERIFY_THRESHOLD=0.65`, `FACE_REVIEW_THRESHOLD=0.45`. `pytest -v`: 6 passed.
- **Phase 4 E2E Verification**: Frontend PR #8 (`student_app/`) merged into `dev`. Verified live on Pixel 7: public registration lookup, hands-free 4-step KYC auto-liveness (`google_mlkit_face_detection`: Look Straight -> Blink -> Turn Left -> Turn Right + Restart + 25s Teacher Review fallback), and safe `pending_review` routing while Python 3.14 dev venv awaits Python 3.12 ML runtime in Phase 5.
- **Phase 5 Backend (Diganta)**: Implemented `backend/app/services/enrollment_service.py`, `FaceEnrollmentResponse` in `backend/app/schemas/identity.py`, `POST /api/v1/students/enroll-face` in `backend/app/api/routes/identity.py`, and `backend/requirements-ml.txt`. Performs quality/diversity selection (5–8 frames), L2-normalized 512-dim centroid consistency check, and transactional `FaceTemplate` upsert without saving raw selfie frames to disk. Runtime verified on Python 3.12.10 (`torch 2.16.0+cpu` + `facenet-pytorch 2.5.3`). `pytest -v`: 7 passed.
- **Phase 5 E2E Verification**: Live Pixel 7 E2E verified with real PyTorch 2.16 CPU + `InceptionResnetV1 (vggface2)` — `2022331556` (`Verified`), hands-free 4-step KYC Face Enrollment (`5 quality frames selected`, `inception_resnet_v1_vggface2`, `200 OK`), backend `pytest -v`: `8 passed`, and `student_app` tests passing (`26 passed`).
