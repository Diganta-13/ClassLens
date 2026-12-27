from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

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


app.dependency_overrides[get_db] = override_get_db
client = TestClient(app)


def test_health_check():
    res = client.get("/health")
    assert res.status_code == 200
    assert res.json() == {"status": "ok", "service": "classlens-backend"}


def test_register_login_and_rbac():
    # Register teacher and student
    t_res = client.post(
        "/api/v1/auth/register",
        json={
            "email": "teacher@sec.ac.bd",
            "full_name": "Course Teacher",
            "password": "password123",
            "role": "teacher",
        },
    )
    assert t_res.status_code == 201

    s_res = client.post(
        "/api/v1/auth/register",
        json={
            "email": "student@sec.ac.bd",
            "full_name": "Test Student",
            "password": "password123",
            "role": "student",
        },
    )
    assert s_res.status_code == 201

    # Login as teacher
    t_login = client.post(
        "/api/v1/auth/login",
        json={"email": "teacher@sec.ac.bd", "password": "password123"},
    )
    assert t_login.status_code == 200
    t_token = t_login.json()["access_token"]

    # Teacher accesses /me and /teacher-only, blocked from /student-only
    assert client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {t_token}"}).status_code == 200
    assert client.get("/api/v1/auth/teacher-only", headers={"Authorization": f"Bearer {t_token}"}).status_code == 200
    assert client.get("/api/v1/auth/student-only", headers={"Authorization": f"Bearer {t_token}"}).status_code == 403

    # Login as student
    s_login = client.post(
        "/api/v1/auth/login",
        json={"email": "student@sec.ac.bd", "password": "password123"},
    )
    assert s_login.status_code == 200
    s_token = s_login.json()["access_token"]

    # Student accesses /student-only, blocked from /teacher-only
    assert client.get("/api/v1/auth/student-only", headers={"Authorization": f"Bearer {s_token}"}).status_code == 200
    assert client.get("/api/v1/auth/teacher-only", headers={"Authorization": f"Bearer {s_token}"}).status_code == 403


def test_teacher_registration_blocked_in_production(monkeypatch):
    from app.core import config

    monkeypatch.setenv("ENVIRONMENT", "production")
    config.get_settings.cache_clear()
    try:
        res = client.post(
            "/api/v1/auth/register",
            json={
                "email": "prod_teacher@sec.ac.bd",
                "full_name": "Prod Teacher",
                "password": "password123",
                "role": "teacher",
            },
        )
        assert res.status_code == 403
    finally:
        monkeypatch.delenv("ENVIRONMENT", raising=False)
        config.get_settings.cache_clear()
