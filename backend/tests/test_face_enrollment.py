import io
import json
import numpy as np
from PIL import Image
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core import config
from app.db.base import Base
from app.db.session import get_db
from app.main import app
from app.models.models import Batch, FaceTemplate, Student, User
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


def _make_sharp_jpeg(seed: int = 0) -> bytes:
    """Create a 120x120 checkerboard-like image with high Laplacian variance & mid brightness."""
    arr = np.full((120, 120, 3), 120, dtype=np.uint8)
    for y in range(0, 120, 8):
        for x in range(0, 120, 8):
            if ((x // 8) + (y // 8) + seed) % 2 == 0:
                arr[y : y + 8, x : x + 8] = 180
    buf = io.BytesIO()
    Image.fromarray(arr).save(buf, format="JPEG", quality=95)
    return buf.getvalue()


class FakeEnrollEngine:
    def __init__(self, embeddings: list[list[float]] | None = None, fail_after: int | None = None):
        self.embeddings = embeddings
        self.fail_after = fail_after
        self._count = 0

    def detect_and_align_face(self, image_bytes: bytes):
        self._count += 1
        if self.fail_after is not None and self._count > self.fail_after:
            return None
        return self._count

    def compute_embedding(self, aligned_face):
        idx = int(aligned_face) - 1
        if self.embeddings is not None:
            vec = np.asarray(self.embeddings[idx % len(self.embeddings)], dtype=np.float32)
        else:
            vec = np.zeros(512, dtype=np.float32)
            vec[0] = 1.0
            vec[(idx % 10) + 1] = 0.05 * (idx + 1)
        vec = vec / np.linalg.norm(vec)
        return [float(x) for x in vec]


def _register_and_login(client: TestClient, email: str, role: str) -> tuple[int, str]:
    reg = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": f"User {email}",
            "password": "password123",
            "role": role,
        },
    )
    user_id = reg.json()["user_id"]
    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": "password123"},
    )
    return user_id, login.json()["access_token"]


def test_face_enrollment_workflow(monkeypatch):
    monkeypatch.setenv("FACE_REVIEW_THRESHOLD", "0.45")
    config.get_settings.cache_clear()
    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)

    verified_uid, verified_token = _register_and_login(client, "v_enroll@sec.ac.bd", "student")
    pending_uid, pending_token = _register_and_login(client, "p_enroll@sec.ac.bd", "student")
    _, teacher_token = _register_and_login(client, "t_enroll@sec.ac.bd", "teacher")

    v_headers = {"Authorization": f"Bearer {verified_token}"}
    p_headers = {"Authorization": f"Bearer {pending_token}"}
    t_headers = {"Authorization": f"Bearer {teacher_token}"}

    db = TestingSessionLocal()
    try:
        batch = Batch(department="CSE", batch_name="2022-23")
        db.add(batch)
        db.flush()
        s_verified = Student(
            user_id=verified_uid,
            registration_no="2022331515",
            official_name="Verified Student",
            batch_id=batch.batch_id,
            verification_status="verified",
        )
        s_pending = Student(
            user_id=pending_uid,
            registration_no="2022331533",
            official_name="Pending Student",
            batch_id=batch.batch_id,
            verification_status="pending_review",
        )
        db.add_all([s_verified, s_pending])
        db.commit()
        verified_student_id = s_verified.student_id
    finally:
        db.close()

    sharp_files = [
        ("frames", (f"f{i}.jpg", _make_sharp_jpeg(i), "image/jpeg"))
        for i in range(6)
    ]

    app.dependency_overrides[get_face_engine] = lambda: FakeEnrollEngine()

    # 1. Unauthenticated -> 401; teacher -> 403; unverified student -> 403
    assert client.post("/api/v1/students/enroll-face", files=sharp_files).status_code == 401
    assert client.post("/api/v1/students/enroll-face", headers=t_headers, files=sharp_files).status_code == 403
    assert client.post("/api/v1/students/enroll-face", headers=p_headers, files=sharp_files).status_code == 403

    # 2. Fewer than 5 submitted frames -> 400
    assert client.post(
        "/api/v1/students/enroll-face",
        headers=v_headers,
        files=sharp_files[:4],
    ).status_code == 400

    # 3. 6 valid frames -> 200, 512-dim unit-norm vector saved
    res_ok = client.post("/api/v1/students/enroll-face", headers=v_headers, files=sharp_files)
    assert res_ok.status_code == 200
    data = res_ok.json()
    assert data["enrolled"] is True
    assert data["selected_frames"] == 6
    assert data["model_version"] == "inception_resnet_v1_vggface2"

    db = TestingSessionLocal()
    try:
        tpl = db.query(FaceTemplate).filter(FaceTemplate.student_id == verified_student_id).first()
        assert tpl is not None
        emb = json.loads(tpl.embedding_json)
        assert len(emb) == 512
        assert abs(float(np.linalg.norm(emb)) - 1.0) < 1e-4
    finally:
        db.close()

    # 4. 10 frames -> selects at most 8 & upserts without duplicate rows
    ten_files = [
        ("frames", (f"f{i}.jpg", _make_sharp_jpeg(i), "image/jpeg"))
        for i in range(10)
    ]
    app.dependency_overrides[get_face_engine] = lambda: FakeEnrollEngine()
    res_ten = client.post("/api/v1/students/enroll-face", headers=v_headers, files=ten_files)
    assert res_ten.status_code == 200
    assert 5 <= res_ten.json()["selected_frames"] <= 8

    db = TestingSessionLocal()
    try:
        count = db.query(FaceTemplate).filter(FaceTemplate.student_id == verified_student_id).count()
        assert count == 1
    finally:
        db.close()

    # 5. >= 5 submitted, but only 3 have detected faces -> 400
    app.dependency_overrides[get_face_engine] = lambda: FakeEnrollEngine(fail_after=3)
    res_few_faces = client.post("/api/v1/students/enroll-face", headers=v_headers, files=sharp_files)
    assert res_few_faces.status_code == 400

    # 6. Mixed/inconsistent faces -> 400
    mixed_embs = [
        [1.0, 0.0] + [0.0] * 510,
        [1.0, 0.0] + [0.0] * 510,
        [1.0, 0.0] + [0.0] * 510,
        [0.0, 1.0] + [0.0] * 510,
        [0.0, 1.0] + [0.0] * 510,
        [-1.0, 0.0] + [0.0] * 510,
    ]
    app.dependency_overrides[get_face_engine] = lambda: FakeEnrollEngine(embeddings=mixed_embs)
    res_mixed = client.post("/api/v1/students/enroll-face", headers=v_headers, files=sharp_files)
    assert res_mixed.status_code == 400

    app.dependency_overrides.pop(get_face_engine, None)
    config.get_settings.cache_clear()
