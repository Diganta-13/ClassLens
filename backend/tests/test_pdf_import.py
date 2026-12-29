import io
import fitz  # PyMuPDF
from PIL import Image
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core import config
from app.db.base import Base
from app.db.session import get_db
from app.main import app

engine = create_engine(
    "sqlite://",
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base.metadata.create_all(bind=engine)


def override_get_db():
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


def _create_synthetic_pdf() -> bytes:
    doc = fitz.open()

    # Create a small portrait PNG in memory
    img = Image.new("RGB", (80, 80), color=(40, 120, 200))
    img_buf = io.BytesIO()
    img.save(img_buf, format="PNG")
    img_bytes = img_buf.getvalue()

    # Page 1: Valid student with portrait
    p1 = doc.new_page()
    p1.insert_text((50, 50), "Department: CSE\nBatch: 2022\nName: Dipto Roy\nRegistration No: 2022331515\nBlood Group: O+")
    p1.insert_image(fitz.Rect(50, 150, 130, 230), stream=img_bytes)

    # Page 2: Valid student without portrait
    p2 = doc.new_page()
    p2.insert_text((50, 50), "Department: CSE\nBatch: 2022\nName: Trisha Chakroborty\nRegistration No: 2022331533")

    # Page 3: Duplicate registration_no inside the same PDF
    p3 = doc.new_page()
    p3.insert_text((50, 50), "Department: CSE\nBatch: 2022\nName: Dipto Roy\nRegistration No: 2022331515")

    pdf_bytes = doc.tobytes()
    doc.close()
    return pdf_bytes


def _get_token(client: TestClient, email: str, role: str) -> str:
    client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": f"Test {role}",
            "password": "password123",
            "role": role,
        },
    )
    res = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": "password123"},
    )
    return res.json()["access_token"]


def test_pdf_import_workflow(tmp_path, monkeypatch):
    monkeypatch.setenv("MEDIA_ROOT", str(tmp_path / "media"))
    config.get_settings.cache_clear()
    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)

    teacher_token = _get_token(client, "t_import@sec.ac.bd", "teacher")
    student_token = _get_token(client, "s_import@sec.ac.bd", "student")
    t_headers = {"Authorization": f"Bearer {teacher_token}"}
    s_headers = {"Authorization": f"Bearer {student_token}"}

    pdf_bytes = _create_synthetic_pdf()

    # 1. Student blocked from preview (403)
    res_forbidden = client.post(
        "/api/v1/imports/pdf/preview",
        headers=s_headers,
        files={"file": ("batch.pdf", pdf_bytes, "application/pdf")},
    )
    assert res_forbidden.status_code == 403

    # 2. Teacher previews synthetic PDF
    res_preview = client.post(
        "/api/v1/imports/pdf/preview",
        headers=t_headers,
        files={"file": ("batch.pdf", pdf_bytes, "application/pdf")},
    )
    assert res_preview.status_code == 200
    candidates = res_preview.json()["candidates"]
    assert len(candidates) == 3

    assert candidates[0]["registration_no"] == "2022331515"
    assert candidates[0]["official_name"] == "Dipto Roy"
    assert candidates[0]["id_photo_preview_url"] is not None
    assert candidates[0]["is_duplicate"] is False

    assert candidates[1]["registration_no"] == "2022331533"
    assert "No usable ID-card portrait found" in candidates[1]["warnings"]

    assert candidates[2]["is_duplicate"] is True
    assert candidates[2]["duplicate_source"] == "pdf"

    # 3. Media preview fetch auth
    preview_url = candidates[0]["id_photo_preview_url"]
    assert client.get(preview_url).status_code == 401
    assert client.get(preview_url, headers=s_headers).status_code == 403
    assert client.get(preview_url, headers=t_headers).status_code == 200

    # 4. Confirm import
    res_confirm = client.post(
        "/api/v1/imports/pdf/confirm",
        headers=t_headers,
        json={
            "department": "CSE",
            "batch_name": "2022",
            "duplicate_resolution": "skip",
            "students": [
                {
                    "registration_no": "2022331515",
                    "official_name": "Dipto Roy",
                    "id_photo_preview_url": preview_url,
                },
                {
                    "registration_no": "2022331533",
                    "official_name": "Trisha Chakroborty",
                    "id_photo_preview_url": None,
                },
            ],
        },
    )
    assert res_confirm.status_code == 201
    confirm_data = res_confirm.json()
    assert confirm_data["created"] == 2
    assert confirm_data["skipped"] == 0
    batch_id = confirm_data["batch_id"]

    # 5. Repeat confirm with skip -> 0 created, 2 skipped
    res_repeat = client.post(
        "/api/v1/imports/pdf/confirm",
        headers=t_headers,
        json={
            "department": "CSE",
            "batch_name": "2022",
            "duplicate_resolution": "skip",
            "students": [
                {"registration_no": "2022331515", "official_name": "Dipto Roy"},
                {"registration_no": "2022331533", "official_name": "Trisha Chakroborty"},
            ],
        },
    )
    assert res_repeat.status_code == 201
    assert res_repeat.json()["skipped"] == 2

    # 6. List batches & students
    res_batches = client.get("/api/v1/batches", headers=t_headers)
    assert res_batches.status_code == 200
    assert res_batches.json()[0]["student_count"] == 2

    res_students = client.get(f"/api/v1/batches/{batch_id}/students", headers=t_headers)
    assert res_students.status_code == 200
    students = res_students.json()
    assert len(students) == 2
    id_photo_url = students[0]["id_photo_url"]
    assert id_photo_url is not None
    assert client.get(id_photo_url, headers=t_headers).status_code == 200

    # 7. Manual add without photo -> pending_manual_review, 409 on duplicate
    res_manual = client.post(
        f"/api/v1/batches/{batch_id}/students",
        headers=t_headers,
        data={"official_name": "Diganta Halder", "registration_no": "2022331556"},
    )
    assert res_manual.status_code == 201
    assert res_manual.json()["verification_status"] == "pending_manual_review"
    assert res_manual.json()["id_photo_url"] is None

    res_dup = client.post(
        f"/api/v1/batches/{batch_id}/students",
        headers=t_headers,
        data={"official_name": "Diganta Halder", "registration_no": "2022331556"},
    )
    assert res_dup.status_code == 409

    # 8. Safe batch student delete (403 student, 200 delete, 404 repeat, 409 with attendance)
    manual_student_id = res_manual.json()["student_id"]
    assert client.delete(
        f"/api/v1/batches/{batch_id}/students/{manual_student_id}",
        headers=s_headers,
    ).status_code == 403

    del_res = client.delete(
        f"/api/v1/batches/{batch_id}/students/{manual_student_id}",
        headers=t_headers,
    )
    assert del_res.status_code == 200
    assert del_res.json() == {"deleted": True, "student_id": manual_student_id}

    assert client.delete(
        f"/api/v1/batches/{batch_id}/students/{manual_student_id}",
        headers=t_headers,
    ).status_code == 404

    # Seed an attendance record for remaining student -> 409 Conflict
    from app.models.models import AttendanceRecord, AttendanceSession, ClassroomDisplay, Course
    from datetime import date

    remaining_student_id = students[0]["student_id"]
    db = TestingSessionLocal()
    try:
        teacher_user_id = client.get("/api/v1/auth/me", headers=t_headers).json()["user_id"]
        course = Course(
            course_code="CSE-101",
            course_name="Intro",
            teacher_id=teacher_user_id,
            batch_id=batch_id,
            course_start_date=date(2026, 12, 1),
        )
        display = ClassroomDisplay(board_identifier="BOARD-DEL-TEST", teacher_id=teacher_user_id)
        db.add_all([course, display])
        db.flush()
        session = AttendanceSession(
            course_id=course.course_id,
            display_id=display.display_id,
            duration_minutes=10,
            qr_refresh_seconds=30,
            lifecycle_state="finalized",
        )
        db.add(session)
        db.flush()
        db.add(
            AttendanceRecord(
                student_id=remaining_student_id,
                session_id=session.session_id,
                status="Present",
            )
        )
        db.commit()
    finally:
        db.close()

    assert client.delete(
        f"/api/v1/batches/{batch_id}/students/{remaining_student_id}",
        headers=t_headers,
    ).status_code == 409

    config.get_settings.cache_clear()
