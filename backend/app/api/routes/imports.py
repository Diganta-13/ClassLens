from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.api.deps import require_role
from app.core.config import get_settings
from app.db.session import get_db
from app.models.models import Student, User
from app.schemas.imports import (
    BatchSummary,
    PdfConfirmRequest,
    PdfConfirmResponse,
    PdfPreviewResponse,
    StudentItem,
)
from app.services import pdf_import_service

router = APIRouter(tags=["imports"])


@router.post("/imports/pdf/preview", response_model=PdfPreviewResponse)
async def preview_pdf_import(
    file: UploadFile = File(...),
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> PdfPreviewResponse:
    if not file.filename or not file.filename.lower().endswith(".pdf"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Only PDF files are supported",
        )
    content = await file.read()
    if not content:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded PDF is empty",
        )
    settings = get_settings()
    return pdf_import_service.preview_pdf(content, db, settings.media_root)


@router.post(
    "/imports/pdf/confirm",
    response_model=PdfConfirmResponse,
    status_code=status.HTTP_201_CREATED,
)
def confirm_pdf_import(
    payload: PdfConfirmRequest,
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> PdfConfirmResponse:
    settings = get_settings()
    return pdf_import_service.confirm_import(
        payload=payload,
        teacher_id=current_user.user_id,
        db=db,
        media_root=settings.media_root,
    )


@router.get("/batches", response_model=list[BatchSummary])
def list_batches(
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> list[BatchSummary]:
    return pdf_import_service.list_batches(db)


@router.get("/batches/{batch_id}/students", response_model=list[StudentItem])
def list_batch_students(
    batch_id: int,
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> list[StudentItem]:
    students = pdf_import_service.list_batch_students(batch_id, db)
    if students is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Batch not found",
        )
    return students


@router.post(
    "/batches/{batch_id}/students",
    response_model=StudentItem,
    status_code=status.HTTP_201_CREATED,
)
async def add_manual_student(
    batch_id: int,
    official_name: str = Form(...),
    registration_no: str = Form(...),
    photo: UploadFile | None = File(None),
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> StudentItem:
    photo_bytes = await photo.read() if photo is not None else None
    settings = get_settings()
    student, err = pdf_import_service.add_manual_student(
        batch_id=batch_id,
        official_name=official_name,
        registration_no=registration_no,
        photo_bytes=photo_bytes,
        db=db,
        media_root=settings.media_root,
    )
    if err == "batch_not_found":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Batch not found",
        )
    if err == "duplicate_registration_no":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Student with this registration number already exists",
        )
    assert student is not None
    return student


@router.delete("/batches/{batch_id}/students/{student_id}")
def delete_batch_student(
    batch_id: int,
    student_id: int,
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> dict[str, bool | int]:
    deleted, err = pdf_import_service.delete_batch_student(
        batch_id=batch_id,
        student_id=student_id,
        db=db,
    )
    if err == "not_found":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Student not found in this batch",
        )
    if err == "has_attendance":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Student has attendance history and cannot be deleted; drop them from the course roster instead",
        )
    return {"deleted": deleted, "student_id": student_id}


@router.get("/media/previews/{filename}")
def get_preview_photo(
    filename: str,
    _: User = Depends(require_role("teacher")),
) -> FileResponse:
    settings = get_settings()
    safe_name = Path(filename).name
    path = Path(settings.media_root) / "previews" / safe_name
    if not path.is_file():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Preview image not found",
        )
    return FileResponse(path)


@router.get("/media/students/{student_id}/id-photo")
def get_student_id_photo(
    student_id: int,
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> FileResponse:
    student = db.query(Student).filter(Student.student_id == student_id).first()
    if student is None or not student.id_photo_path:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Student ID photo not found",
        )
    path = Path(student.id_photo_path)
    if not path.is_file():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Student ID photo file missing",
        )
    return FileResponse(path)
