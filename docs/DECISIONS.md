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

## Unresolved Decisions (To Be Finalized During Implementation)
1. **OCR Engine Choice**: Adopted **PyMuPDF-first** native text + image/region extraction with **Tesseract (`pytesseract`) fallback** for scanned pages (gracefully handling missing system Tesseract binary with a warning). `PaddleOCR` remains optional if noisy scanned PDFs require higher accuracy.
2. **Face Matching Thresholds**: Exact cosine/Euclidean similarity thresholds for auto-verify, `Pending Review`, and reject (must be calibrated with genuine and different-person test samples in Phases 4–5).
3. **QR Grace Period Duration**: Exact completion grace period (in seconds) when a QR rotates or session ends mid-face-check.
4. **Hosting Provider**: Specific cloud host for FastAPI + PyTorch + PostgreSQL + Board webpage (must support PyTorch memory/CPU and WebSockets).
