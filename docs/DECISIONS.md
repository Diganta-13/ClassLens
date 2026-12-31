# Architectural & Design Decisions

## Approved Decisions
1. **Dynamic QR + Live Face Verification**: Replaced original proposal's 3–5 classroom-photo capture method with teacher-controlled rotating QR + individual student live face verification and basic liveness.
2. **Pretrained CNN**: Retain `MTCNN` + pretrained `InceptionResnetV1` (VGGFace2, 512-dim embeddings); do not train a CNN from scratch.
3. **Monolithic Backend**: Single FastAPI application; no microservices. Face processing and OCR run as in-process modules.
4. **No Separate Admin Panel**: First teacher with the official batch PDF imports it; records are shared centrally by Department and Batch.
5. **Full Batch Enrollment (Option A)**: Course creation automatically enrolls all verified students in the selected Department + Batch.
6. **Late-Added Student Rule**: Students added after course start are auto-enrolled and marked `Absent` for earlier finalized sessions (no late-joining exemption).
7. **Simple Session Lifecycle**: `Scheduled -> Active -> Closed to new scans -> Teacher Review -> Finalized` (or `Cancelled`). No complex pause/resume.
8. **Excel Format**: `Registration No.`, `Student Name`, one column per finalized class date (`P`/`A`), and `Attendance %` as the final column.
9. **Backlog / Repeater Enrollment & Safe Dropout Delete (Phase 3.5)**: Teachers can individually enroll an existing student from any batch into a single course roster (`POST /api/v1/courses/{course_id}/roster`) without affecting other courses, and toggle roster status between `active` and `dropped` (`PATCH /api/v1/courses/{course_id}/roster/{student_id}`). Batch student hard-delete (`DELETE /api/v1/batches/{batch_id}/students/{student_id}`) is allowed only when the student has no `attendance_records` (also cleaning up `course_roster`, `face_templates`, and disk photo); otherwise return `409 Conflict` so historical attendance is preserved.
10. **4-Step KYC Auto-Liveness Sequence (Phase 4)**: Finalized hands-free `google_mlkit_face_detection` flow: Look Straight (500ms hold) -> Blink -> Turn Left -> Turn Right (smile step intentionally omitted for classroom appropriateness), with Restart button and 25s Teacher Review fallback (`liveness_passed: false`).
11. **Mobile EXIF, Multi-Pose Scoring & PyTorch 2.6+ Compat (Phase 5)**: Applied `ImageOps.exif_transpose()` before Pillow `"L"`/`"RGB"` conversion in `face_service.py` so rotated mobile front-camera JPEGs align properly for MTCNN. `verify-identity` uses `max(centroid_similarity, top2_mean_similarity)` across usable KYC frames against the frontal ID photo. `FacenetPyTorchEngine._ensure_loaded()` temporarily wraps `torch.load` with `weights_only=False` inside a `threading.Lock()` + `try ... finally` block so `facenet-pytorch==2.5.3` loads legacy MTCNN checkpoints on PyTorch 2.6+.

## Unresolved Decisions (To Be Finalized During Implementation)
1. **OCR Engine Choice**: Adopted **PyMuPDF-first** native text + image/region extraction with **Tesseract (`pytesseract`) fallback** for scanned pages (gracefully handling missing system Tesseract binary with a warning). `PaddleOCR` remains optional if noisy scanned PDFs require higher accuracy.
2. **Face Matching Thresholds**: Provisional defaults set in `.env.example` / `config.py`: `FACE_VERIFY_THRESHOLD=0.65` (`verified`) and `FACE_REVIEW_THRESHOLD=0.45` (`pending_review`; below -> `rejected`). Must be calibrated with genuine and different-person test samples in Phases 4–5. **Runtime note**: `backend/.venv` is now verified on Python 3.12.10 with `torch 2.16.0+cpu` + `facenet-pytorch 2.5.3` (optional ML deps listed in `backend/requirements-ml.txt`).
3. **QR Grace Period Duration**: Exact completion grace period (in seconds) when a QR rotates or session ends mid-face-check.
4. **Hosting Provider**: Specific cloud host for FastAPI + PyTorch + PostgreSQL + Board webpage (must support PyTorch memory/CPU and WebSockets).
