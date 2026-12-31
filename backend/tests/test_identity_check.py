import io
from PIL import Image
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core import config
from app.db.base import Base
from app.db.session import get_db
from app.main import app
from app.models.models import Batch, Student
from app.services.face_service import get_face_engine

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


def _make_jpeg_bytes(color=(120, 140, 160)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (120, 120), color=color).save(buf, format="JPEG")
    return buf.getvalue()


class FakeFaceEngine:
    def __init__(self, id_emb=None, live_emb=None, id_face_ok=True, live_face_ok=True):
        self.id_emb = id_emb or [1.0, 0.0, 0.0]
        self.live_emb = live_emb or [1.0, 0.0, 0.0]
        self.id_face_ok = id_face_ok
        self.live_face_ok = live_face_ok
        self._call = 0

    def detect_and_align_face(self, image_bytes: bytes):
        self._call += 1
        if self._call == 1:
            return "id_face" if self.id_face_ok else None
        return "live_face" if self.live_face_ok else None

    def compute_embedding(self, aligned_face):
        if aligned_face == "id_face":
            return self.id_emb
        return self.live_emb


def _get_teacher_token(client: TestClient) -> str:
    client.post(
        "/api/v1/auth/register",
        json={
            "email": "t_idcheck@sec.ac.bd",
            "full_name": "Teacher",
            "password": "password123",
            "role": "teacher",
        },
    )
    res = client.post(
        "/api/v1/auth/login",
        json={"email": "t_idcheck@sec.ac.bd", "password": "password123"},
    )
    return res.json()["access_token"]


def test_public_lookup_and_verify_identity(tmp_path, monkeypatch):
    monkeypatch.setenv("FACE_VERIFY_THRESHOLD", "0.65")
    monkeypatch.setenv("FACE_REVIEW_THRESHOLD", "0.45")
    config.get_settings.cache_clear()
    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)

    # Seed batch + student with photo + student without photo
    photo_path = tmp_path / "student_id.jpg"
    photo_path.write_bytes(_make_jpeg_bytes())

    db = TestingSessionLocal()
    try:
        batch = Batch(department="CSE", batch_name="2022-23")
        db.add(batch)
        db.flush()
        s_photo = Student(
            registration_no="2022331515",
            official_name="Dipto Roy",
            batch_id=batch.batch_id,
            id_photo_path=str(photo_path),
            verification_status="pending",
        )
        s_nophoto = Student(
            registration_no="2022331599",
            official_name="No Photo Student",
            batch_id=batch.batch_id,
            id_photo_path=None,
            verification_status="pending_manual_review",
        )
        db.add_all([s_photo, s_nophoto])
        db.commit()
    finally:
        db.close()

    # 1. Public lookup returns safe fields only (no id_photo_url)
    pub_res = client.get("/api/v1/students/lookup/2022331515")
    assert pub_res.status_code == 200
    pub_data = pub_res.json()
    assert pub_data["registration_no"] == "2022331515"
    assert pub_data["has_id_photo"] is True
    assert "id_photo_url" not in pub_data
    assert client.get("/api/v1/students/lookup/9999999999").status_code == 404

    # 2. Existing teacher-only lookup query route still works
    t_token = _get_teacher_token(client)
    t_res = client.get(
        "/api/v1/students/lookup?registration_no=2022331515",
        headers={"Authorization": f"Bearer {t_token}"},
    )
    assert t_res.status_code == 200
    assert t_res.json()["department"] == "CSE"

    live_bytes = _make_jpeg_bytes((100, 100, 100))

    # 3. Unknown reg_no -> 404; empty frames -> 400
    assert client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "9999999999", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    ).status_code == 404
    assert client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", b"", "image/jpeg"))],
    ).status_code == 400

    # 4. Missing ID photo -> pending_review
    res_no_photo = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331599", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_no_photo.status_code == 200
    assert res_no_photo.json()["status"] == "pending_review"
    assert res_no_photo.json()["similarity_score"] is None

    # 5. liveness_passed=False -> pending_review
    res_no_live = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "false"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_no_live.status_code == 200
    assert res_no_live.json()["status"] == "pending_review"

    # 6. High similarity (>= 0.65) -> verified
    app.dependency_overrides[get_face_engine] = lambda: FakeFaceEngine(
        id_emb=[1.0, 0.0, 0.0], live_emb=[0.95, 0.1, 0.0]
    )
    res_ok = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_ok.status_code == 200
    assert res_ok.json()["status"] == "verified"
    assert res_ok.json()["similarity_score"] >= 0.65

    # Verify persisted in DB
    db = TestingSessionLocal()
    try:
        assert db.query(Student).filter(Student.registration_no == "2022331515").first().verification_status == "verified"
    finally:
        db.close()

    # 7. Borderline similarity (0.50) -> pending_review
    app.dependency_overrides[get_face_engine] = lambda: FakeFaceEngine(
        id_emb=[1.0, 0.0, 0.0], live_emb=[0.5, 0.866, 0.0]
    )
    res_border = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_border.status_code == 200
    assert res_border.json()["status"] == "pending_review"

    # 8. Low similarity (0.0) -> rejected
    app.dependency_overrides[get_face_engine] = lambda: FakeFaceEngine(
        id_emb=[1.0, 0.0, 0.0], live_emb=[0.0, 1.0, 0.0]
    )
    res_low = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_low.status_code == 200
    assert res_low.json()["status"] == "rejected"

    # 9. Undetectable face in ID photo or live frame -> pending_review
    app.dependency_overrides[get_face_engine] = lambda: FakeFaceEngine(id_face_ok=False)
    res_no_id_face = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_no_id_face.status_code == 200
    assert res_no_id_face.json()["status"] == "pending_review"

    app.dependency_overrides[get_face_engine] = lambda: FakeFaceEngine(live_face_ok=False)
    res_no_live_face = client.post(
        "/api/v1/students/verify-identity",
        data={"registration_no": "2022331515", "liveness_passed": "true"},
        files=[("frames", ("f.jpg", live_bytes, "image/jpeg"))],
    )
    assert res_no_live_face.status_code == 200
    assert res_no_live_face.json()["status"] == "pending_review"

    app.dependency_overrides.pop(get_face_engine, None)
    config.get_settings.cache_clear()


def test_exif_orientation_transposed():
    from app.services.face_service import evaluate_frame_quality

    img = Image.new("RGB", (120, 80), color=(128, 128, 128))
    exif = img.getexif()
    exif[274] = 6  # Orientation = 6 (Rotate 90 CW)
    buf = io.BytesIO()
    img.save(buf, format="JPEG", exif=exif)

    quality = evaluate_frame_quality(buf.getvalue())
    # After EXIF transpose, 120x80 becomes 80x120
    assert quality.width == 80
    assert quality.height == 120
