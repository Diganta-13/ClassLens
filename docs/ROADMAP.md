# Development Roadmap

## 1. Development Phases (10-Week Schedule)
| Phase | Week | Main Work | Done When |
| :--- | :--- | :--- | :--- |
| **1. Setup** | 1 | Repository, FastAPI skeleton, Flutter apps, DB & API contract | Test accounts can log in |
| **2. PDF Import** | 2 | Card detection/crop, OCR, photo extraction, preview, duplicate check | Teacher imports a sample batch |
| **3. Course Roster** | 3 | Shared batch DB, create course, auto-enroll full batch | Roster count matches verified batch count |
| **4. Identity Check** | 4 | Registration lookup, live liveness, ID-photo face comparison, review fallback | Correct student passes; wrong-person test rejected/reviewed |
| **5. Face Enrollment** | 5 | Live frames, quality scoring, select 5–8 frames, save template | Verified student has reusable template |
| **6. Board Pairing** | 6 | Board webpage, pairing QR/code, saved pairing | Teacher pairs once and reuses board |
| **7. Dynamic QR** | 6–7 | Teacher-controlled duration/refresh, WebSocket display | QR rotates; expired token is rejected |
| **8. Attendance** | 7–8 | QR scan, face/liveness, duplicate prevention, review, absent, finalization | Correct Present/Absent results |
| **9. Excel** | 8 | Date-wise report and percentage as last column | Excel matches database |
| **10. Hosting/Demo** | 9–10 | Edge-case tests, deploy backend/DB/board, build APKs, E2E test | Teacher can run complete demo |

## 2. Team Responsibilities
- **Diganta Halder (Roll 56) — AI/ML**: MTCNN, face alignment, ID-photo comparison, `InceptionResnetV1` embeddings, frame quality scoring, liveness integration, threshold calibration & evaluation.
- **Dipto Roy (Roll 15) — Backend**: FastAPI, SQLAlchemy/PostgreSQL, authentication, OCR, shared student data, roster, board pairing, QR/session logic, attendance, Excel export, hosting.
- **Trisha Chakroborty (Roll 33) — Flutter**: Teacher & Student Android apps, import/review UI, course screens, QR scanner, camera flows, attendance review, student history.

## 3. Final Acceptance Checklist
1. Teacher login works securely.
2. Batch PDF import extracts and previews records.
3. Shared database allows another teacher to retrieve the same batch without re-uploading.
4. Student authenticity (lookup + ID-photo/live-face + liveness + review fallback) works.
5. Face enrollment selects 5–8 good live frames and stores template.
6. Full Batch Enrollment adds all verified students on course creation.
7. Board pairing works once and is reusable across courses.
8. Dynamic QR rotates per teacher-configured duration and refresh interval.
9. Attendance marks valid students `Present` and rejects duplicate/expired/wrong-session scans.
10. Teacher review resolves `Pending Review` cases and logs edits.
11. Absent calculation marks all remaining roster students `Absent` at finalization.
12. Student privacy restricts students to viewing only their own attendance.
13. Excel report matches exact format (Registration No., Student Name, date columns, `Attendance %`).
14. Hosted demonstration connects Teacher App, Student App, and Board to the same hosted system.
