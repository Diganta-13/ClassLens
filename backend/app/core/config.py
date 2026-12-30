from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    app_name: str = "ClassLens API"
    environment: str = "development"
    database_url: str = "sqlite:///./classlens_local.db"

    jwt_secret_key: str = "change-me-in-production"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60

    qr_signing_key: str = "change-qr-key-in-production"
    media_root: str = "media"
    cors_origins: str = "*"

    # Provisional face verification thresholds (calibrate on real samples in Phases 4–5)
    face_verify_threshold: float = 0.65
    face_review_threshold: float = 0.45

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache
def get_settings() -> Settings:
    """Return cached settings instance."""
    return Settings()
