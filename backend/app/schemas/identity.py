from typing import Literal

from pydantic import BaseModel


class PublicStudentLookupResponse(BaseModel):
    student_id: int
    registration_no: str
    official_name: str
    has_id_photo: bool
    verification_status: str


class IdentityVerificationResponse(BaseModel):
    status: Literal["verified", "pending_review", "rejected"]
    similarity_score: float | None = None
    detail: str


class FaceEnrollmentResponse(BaseModel):
    enrolled: bool
    selected_frames: int
    model_version: str
