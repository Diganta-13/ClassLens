import io
import re
import shutil
import uuid
from pathlib import Path

import fitz  # PyMuPDF
from PIL import Image
import pytesseract
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.models.models import Batch, BatchImport, Student
from app.schemas.imports import (
    BatchSummary,
    PdfConfirmRequest,
    PdfConfirmResponse,
    PdfPreviewResponse,
    PreviewCandidate,
    StudentItem,
)

REG_PATTERN = re.compile(r"(?:Reg(?:istration)?(?:\s*No\.?)?\s*[:\-]?\s*)(\d{6,15})", re.IGNORECASE)
NAME_PATTERN = re.compile(r"(?:Name\s*[:\-]\s*)([A-Za-z][A-Za-z\s.\-]{1,100})", re.IGNORECASE)
DEPT_PATTERN = re.compile(r"(?:Dept\.?|Department\s*[:\-]\s*)([A-Za-z0-9\s&.\-]{2,60})", re.IGNORECASE)
BATCH_PATTERN = re.compile(r"(?:Batch|Session\s*[:\-]\s*)([A-Za-z0-9\s\-]{2,40})", re.IGNORECASE)


def _ensure_media_dirs(media_root: str) -> tuple[Path, Path]:
    root = Path(media_root)
    previews = root / "previews"
    id_photos = root / "id_photos"
    previews.mkdir(parents=True, exist_ok=True)
    id_photos.mkdir(parents=True, exist_ok=True)
    return previews, id_photos


def _extract_fields_from_text(text: str) -> tuple[str, str, str, str, list[str], float]:
    warnings: list[str] = []
    reg_match = REG_PATTERN.search(text)
    name_match = NAME_PATTERN.search(text)
    dept_match = DEPT_PATTERN.search(text)
    batch_match = BATCH_PATTERN.search(text)

    reg_no = reg_match.group(1).strip() if reg_match else ""
    name = name_match.group(1).strip().splitlines()[0] if name_match else ""
    dept = dept_match.group(1).strip().splitlines()[0] if dept_match else ""
    batch_name = batch_match.group(1).strip().splitlines()[0] if batch_match else ""

    score = 1.0
    if not reg_no:
        warnings.append("Missing or unreadable registration number")
        score -= 0.4
    if not name:
        warnings.append("Missing or unreadable student name")
        score -= 0.3
    if not dept:
        warnings.append("Missing department")
        score -= 0.15
    if not batch_name:
        warnings.append("Missing batch/session")
        score -= 0.15

    return reg_no, name, dept, batch_name, warnings, max(0.0, round(score, 2))


def _save_preview_image(image_bytes: bytes, previews_dir: Path) -> str | None:
    try:
        img = Image.open(io.BytesIO(image_bytes)).convert("RGB")
        if img.width < 20 or img.height < 20:
            return None
        filename = f"{uuid.uuid4().hex}.jpg"
        img.save(previews_dir / filename, format="JPEG", quality=90)
        return f"/api/v1/media/previews/{filename}"
    except Exception:
        return None


def preview_pdf(file_bytes: bytes, db: Session, media_root: str) -> PdfPreviewResponse:
    """Parse batch ID-card PDF using PyMuPDF first, with Tesseract OCR fallback."""
    previews_dir, _ = _ensure_media_dirs(media_root)
    doc = fitz.open(stream=file_bytes, filetype="pdf")

    existing_regs = {
        row[0] for row in db.query(Student.registration_no).all()
    }
    seen_in_pdf: set[str] = set()
    candidates: list[PreviewCandidate] = []

    for page_index in range(len(doc)):
        page = doc[page_index]
        text = page.get_text("text").strip()
        ocr_warnings: list[str] = []

        if len(text) < 15:
            # Fallback to Tesseract OCR for scanned pages
            try:
                pix = page.get_pixmap(dpi=200)
                img = Image.open(io.BytesIO(pix.tobytes("png")))
                text = pytesseract.image_to_string(img).strip()
            except pytesseract.TesseractNotFoundError:
                ocr_warnings.append("Tesseract OCR binary not installed; scanned page could not be OCR'd")
            except Exception:
                ocr_warnings.append("OCR fallback failed on scanned page")

        reg_no, name, dept, batch_name, warnings, confidence = _extract_fields_from_text(text)
        warnings.extend(ocr_warnings)

        # Extract first usable portrait image on the page
        preview_url: str | None = None
        for img_info in page.get_images(full=True):
            xref = img_info[0]
            base_img = doc.extract_image(xref)
            if base_img and base_img.get("image"):
                preview_url = _save_preview_image(base_img["image"], previews_dir)
                if preview_url:
                    break

        if preview_url is None:
            warnings.append("No usable ID-card portrait found")

        is_duplicate = False
        duplicate_source: str | None = None
        if reg_no:
            if reg_no in seen_in_pdf:
                is_duplicate = True
                duplicate_source = "pdf"
            elif reg_no in existing_regs:
                is_duplicate = True
                duplicate_source = "database"
            seen_in_pdf.add(reg_no)

        candidates.append(
            PreviewCandidate(
                registration_no=reg_no,
                official_name=name,
                department=dept,
                batch_name=batch_name,
                id_photo_preview_url=preview_url,
                confidence=confidence,
                warnings=warnings,
                is_duplicate=is_duplicate,
                duplicate_source=duplicate_source,  # type: ignore[arg-type]
            )
        )

    doc.close()
    return PdfPreviewResponse(candidates=candidates)


def _promote_preview_photo(preview_url: str | None, previews_dir: Path, id_photos_dir: Path) -> str | None:
    if not preview_url:
        return None
    filename = Path(preview_url).name
    src = previews_dir / filename
    if not src.exists():
        return None
    dest_name = f"{uuid.uuid4().hex}{src.suffix or '.jpg'}"
    dest = id_photos_dir / dest_name
    shutil.move(str(src), str(dest))
    return str(dest)


def confirm_import(
    payload: PdfConfirmRequest,
    teacher_id: int,
    db: Session,
    media_root: str,
) -> PdfConfirmResponse:
    """Confirm and persist parsed students in a single SQLAlchemy transaction."""
    previews_dir, id_photos_dir = _ensure_media_dirs(media_root)

    batch = (
        db.query(Batch)
        .filter(
            Batch.department == payload.department.strip(),
            Batch.batch_name == payload.batch_name.strip(),
        )
        .first()
    )
    if batch is None:
        batch = Batch(
            department=payload.department.strip(),
            batch_name=payload.batch_name.strip(),
        )
        db.add(batch)
        db.flush()

    created = 0
    updated = 0
    skipped = 0

    for item in payload.students:
        reg_no = item.registration_no.strip()
        existing = db.query(Student).filter(Student.registration_no == reg_no).first()
        if existing is not None:
            if payload.duplicate_resolution == "update":
                existing.official_name = item.official_name.strip()
                existing.batch_id = batch.batch_id
                promoted = _promote_preview_photo(item.id_photo_preview_url, previews_dir, id_photos_dir)
                if promoted:
                    existing.id_photo_path = promoted
                updated += 1
            else:
                skipped += 1
            continue

        photo_path = _promote_preview_photo(item.id_photo_preview_url, previews_dir, id_photos_dir)
        student = Student(
            registration_no=reg_no,
            official_name=item.official_name.strip(),
            batch_id=batch.batch_id,
            id_photo_path=photo_path,
            verification_status="pending" if photo_path else "pending_manual_review",
        )
        db.add(student)
        created += 1

    batch_import = BatchImport(
        batch_id=batch.batch_id,
        uploaded_by=teacher_id,
        file_name=f"{payload.department}_{payload.batch_name}.pdf",
        records_imported=created + updated,
        status="completed",
    )
    db.add(batch_import)
    db.commit()

    return PdfConfirmResponse(
        batch_id=batch.batch_id,
        created=created,
        updated=updated,
        skipped=skipped,
    )


def list_batches(db: Session) -> list[BatchSummary]:
    rows = (
        db.query(
            Batch.batch_id,
            Batch.department,
            Batch.batch_name,
            func.count(Student.student_id).label("student_count"),
        )
        .outerjoin(Student, Student.batch_id == Batch.batch_id)
        .group_by(Batch.batch_id)
        .order_by(Batch.department, Batch.batch_name)
        .all()
    )
    return [
        BatchSummary(
            batch_id=r.batch_id,
            department=r.department,
            batch_name=r.batch_name,
            student_count=r.student_count,
        )
        for r in rows
    ]


def list_batch_students(batch_id: int, db: Session) -> list[StudentItem] | None:
    batch = db.query(Batch).filter(Batch.batch_id == batch_id).first()
    if batch is None:
        return None
    students = (
        db.query(Student)
        .filter(Student.batch_id == batch_id)
        .order_by(Student.registration_no)
        .all()
    )
    return [
        StudentItem(
            student_id=s.student_id,
            registration_no=s.registration_no,
            official_name=s.official_name,
            id_photo_url=f"/api/v1/media/students/{s.student_id}/id-photo" if s.id_photo_path else None,
            verification_status=s.verification_status,
        )
        for s in students
    ]


def add_manual_student(
    batch_id: int,
    official_name: str,
    registration_no: str,
    photo_bytes: bytes | None,
    db: Session,
    media_root: str,
) -> tuple[StudentItem | None, str | None]:
    """Manually add a student to a batch. Returns (StudentItem, error_code)."""
    batch = db.query(Batch).filter(Batch.batch_id == batch_id).first()
    if batch is None:
        return None, "batch_not_found"

    reg_clean = registration_no.strip()
    existing = db.query(Student).filter(Student.registration_no == reg_clean).first()
    if existing is not None:
        return None, "duplicate_registration_no"

    photo_path: str | None = None
    if photo_bytes:
        _, id_photos_dir = _ensure_media_dirs(media_root)
        img = Image.open(io.BytesIO(photo_bytes)).convert("RGB")
        dest = id_photos_dir / f"{uuid.uuid4().hex}.jpg"
        img.save(dest, format="JPEG", quality=90)
        photo_path = str(dest)

    student = Student(
        registration_no=reg_clean,
        official_name=official_name.strip(),
        batch_id=batch_id,
        id_photo_path=photo_path,
        verification_status="pending" if photo_path else "pending_manual_review",
    )
    db.add(student)
    db.commit()
    db.refresh(student)

    return (
        StudentItem(
            student_id=student.student_id,
            registration_no=student.registration_no,
            official_name=student.official_name,
            id_photo_url=f"/api/v1/media/students/{student.student_id}/id-photo" if student.id_photo_path else None,
            verification_status=student.verification_status,
        ),
        None,
    )
