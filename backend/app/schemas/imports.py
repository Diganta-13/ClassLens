from typing import Literal
from pydantic import BaseModel, Field


class PreviewCandidate(BaseModel):
    registration_no: str
    official_name: str
    department: str
    batch_name: str
    id_photo_preview_url: str | None = None
    confidence: float = Field(..., ge=0.0, le=1.0)
    warnings: list[str] = Field(default_factory=list)
    is_duplicate: bool = False
    duplicate_source: Literal["pdf", "database"] | None = None


class PdfPreviewResponse(BaseModel):
    candidates: list[PreviewCandidate]


class ConfirmStudentItem(BaseModel):
    registration_no: str = Field(..., min_length=1, max_length=64)
    official_name: str = Field(..., min_length=1, max_length=255)
    id_photo_preview_url: str | None = None


class PdfConfirmRequest(BaseModel):
    department: str = Field(..., min_length=1, max_length=100)
    batch_name: str = Field(..., min_length=1, max_length=100)
    duplicate_resolution: Literal["skip", "update"] = "skip"
    students: list[ConfirmStudentItem] = Field(..., min_length=1)


class PdfConfirmResponse(BaseModel):
    batch_id: int
    created: int
    updated: int
    skipped: int


class BatchSummary(BaseModel):
    batch_id: int
    department: str
    batch_name: str
    student_count: int


class StudentItem(BaseModel):
    student_id: int
    registration_no: str
    official_name: str
    id_photo_url: str | None = None
    verification_status: str
