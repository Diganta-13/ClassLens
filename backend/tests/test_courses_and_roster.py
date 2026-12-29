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


def test_courses_full_batch_enrollment_and_late_add(tmp_path, monkeypatch):
    monkeypatch.setenv("MEDIA_ROOT", str(tmp_path / "media"))
    config.get_settings.cache_clear()
    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)

    t1_token = _get_token(client, "t1_course@sec.ac.bd", "teacher")
    t2_token = _get_token(client, "t2_course@sec.ac.bd", "teacher")
    s_token = _get_token(client, "s_course@sec.ac.bd", "student")

    t1_headers = {"Authorization": f"Bearer {t1_token}"}
    t2_headers = {"Authorization": f"Bearer {t2_token}"}
    s_headers = {"Authorization": f"Bearer {s_token}"}

    # Seed a batch with 2 students via PDF confirm
    confirm_res = client.post(
        "/api/v1/imports/pdf/confirm",
        headers=t1_headers,
        json={
            "department": "CSE",
            "batch_name": "2022-23",
            "duplicate_resolution": "skip",
            "students": [
                {"registration_no": "2022331515", "official_name": "Dipto Roy"},
                {"registration_no": "2022331533", "official_name": "Trisha Chakroborty"},
            ],
        },
    )
    assert confirm_res.status_code == 201
    batch_id = confirm_res.json()["batch_id"]

    # 1. Create course with Full Batch Enrollment -> 201, enrolled_count == 2
    create_res = client.post(
        "/api/v1/courses",
        headers=t1_headers,
        json={
            "course_code": "CSE-350",
            "course_name": "Software Engineering Project",
            "batch_id": batch_id,
            "course_start_date": "2026-12-01",
        },
    )
    assert create_res.status_code == 201
    course = create_res.json()
    assert course["course_code"] == "CSE-350"
    assert course["course_start_date"] == "2026-12-01"
    assert course["enrolled_count"] == 2
    course_id = course["course_id"]

    # 2. Blank course_code / course_name rejected
    bad_blank = client.post(
        "/api/v1/courses",
        headers=t1_headers,
        json={
            "course_code": "   ",
            "course_name": "Valid Name",
            "batch_id": batch_id,
            "course_start_date": "2026-12-01",
        },
    )
    assert bad_blank.status_code == 422

    # 3. Non-existent batch_id returns 404
    bad_batch = client.post(
        "/api/v1/courses",
        headers=t1_headers,
        json={
            "course_code": "CSE-999",
            "course_name": "Missing Batch Course",
            "batch_id": 99999,
            "course_start_date": "2026-12-01",
        },
    )
    assert bad_batch.status_code == 404

    # 4. Student blocked (403) and unauthenticated blocked (401)
    assert client.get("/api/v1/courses").status_code == 401
    assert client.get("/api/v1/courses", headers=s_headers).status_code == 403
    assert client.get(f"/api/v1/courses/{course_id}/roster", headers=s_headers).status_code == 403

    # 5. GET /api/v1/courses returns only the logged-in teacher's courses
    t1_courses = client.get("/api/v1/courses", headers=t1_headers)
    assert t1_courses.status_code == 200
    assert [c["course_id"] for c in t1_courses.json()] == [course_id]

    t2_courses = client.get("/api/v1/courses", headers=t2_headers)
    assert t2_courses.status_code == 200
    assert t2_courses.json() == []

    # 6. Roster access control: owner OK, other teacher 403, missing course 404
    owner_roster = client.get(f"/api/v1/courses/{course_id}/roster", headers=t1_headers)
    assert owner_roster.status_code == 200
    assert [s["registration_no"] for s in owner_roster.json()] == ["2022331515", "2022331533"]
    assert all(s["effective_from"] == "2026-12-01" and s["status"] == "active" for s in owner_roster.json())

    other_roster = client.get(f"/api/v1/courses/{course_id}/roster", headers=t2_headers)
    assert other_roster.status_code == 403

    missing_roster = client.get("/api/v1/courses/99999/roster", headers=t1_headers)
    assert missing_roster.status_code == 404

    # 7. Late-added student via manual add is auto-enrolled
    manual_res = client.post(
        f"/api/v1/batches/{batch_id}/students",
        headers=t1_headers,
        data={"official_name": "Diganta Halder", "registration_no": "2022331556"},
    )
    assert manual_res.status_code == 201

    # 8. Late-added student via PDF confirm (plus duplicate update check) is auto-enrolled without duplicates
    late_confirm = client.post(
        "/api/v1/imports/pdf/confirm",
        headers=t1_headers,
        json={
            "department": "CSE",
            "batch_name": "2022-23",
            "duplicate_resolution": "update",
            "students": [
                {"registration_no": "2022331515", "official_name": "Dipto Roy"},
                {"registration_no": "2022331599", "official_name": "Late Student"},
            ],
        },
    )
    assert late_confirm.status_code == 201
    assert late_confirm.json()["created"] == 1
    assert late_confirm.json()["updated"] == 1

    final_roster = client.get(f"/api/v1/courses/{course_id}/roster", headers=t1_headers)
    assert final_roster.status_code == 200
    assert [s["registration_no"] for s in final_roster.json()] == [
        "2022331515",
        "2022331533",
        "2022331556",
        "2022331599",
    ]
    assert all(s["effective_from"] == "2026-12-01" for s in final_roster.json())

    config.get_settings.cache_clear()
