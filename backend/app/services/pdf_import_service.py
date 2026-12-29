import io
import os
import re
import shutil
import uuid
from pathlib import Path

import numpy as np
from PIL import Image
import pymupdf
import pytesseract
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.models.models import AttendanceRecord, Batch, BatchImport, CourseRoster, FaceTemplate, Student
from app.services.course_service import auto_enroll_student_in_batch_courses
from app.schemas.imports import (
    BatchSummary,
    PdfConfirmRequest,
    PdfConfirmResponse,
    PdfPreviewResponse,
    PreviewCandidate,
    StudentItem,
)

REG_10_PATTERN = re.compile(r"\b(20\d{8})\b")
REG_LABEL_PATTERN = re.compile(r"(?:Reg(?:istration)?(?:\s*No\.?)?\s*[:\-]?\s*)(\d{6,15})", re.IGNORECASE)
NAME_LABEL_PATTERN = re.compile(r"(?:Name\s*[:\-]\s*)([A-Za-z][A-Za-z\s.\-]{1,100})", re.IGNORECASE)
DEPT_PATTERN = re.compile(r"(?:Dept\.?|Department)\s*[:\-]?\s*([A-Za-z]{2,15})", re.IGNORECASE)
SESSION_PATTERN = re.compile(r"(?:Session|Batch)\s*[:\-]?\s*(\d{4}\s*[-–]\s*\d{2,4}|\d{4})", re.IGNORECASE)


def _configure_tesseract() -> bool:
    """Configure pytesseract binary path automatically on Windows/Linux."""
    cmd = shutil.which("tesseract")
    if not cmd:
        for candidate in (
            r"C:\Program Files\Tesseract-OCR\tesseract.exe",
            r"C:\Program Files (x86)\Tesseract-OCR\tesseract.exe",
        ):
            if os.path.isfile(candidate):
                cmd = candidate
                break
    if cmd:
        pytesseract.pytesseract.tesseract_cmd = cmd
        return True
    return False


def _ensure_media_dirs(media_root: str) -> tuple[Path, Path]:
    root = Path(media_root)
    previews = root / "previews"
    id_photos = root / "id_photos"
    previews.mkdir(parents=True, exist_ok=True)
    id_photos.mkdir(parents=True, exist_ok=True)
    return previews, id_photos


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


def _save_pil_preview(img: Image.Image, previews_dir: Path) -> str | None:
    if img.width < 20 or img.height < 20:
        return None
    filename = f"{uuid.uuid4().hex}.jpg"
    img.convert("RGB").save(previews_dir / filename, format="JPEG", quality=90)
    return f"/api/v1/media/previews/{filename}"


def _extract_digital_fields(text: str) -> tuple[str, str, str, str, list[str], float]:
    warnings: list[str] = []
    reg_match = REG_LABEL_PATTERN.search(text) or REG_10_PATTERN.search(text)
    name_match = NAME_LABEL_PATTERN.search(text)
    dept_match = DEPT_PATTERN.search(text)
    batch_match = SESSION_PATTERN.search(text)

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


def _find_contiguous_segments(mask: np.ndarray, min_len: int = 120) -> list[tuple[int, int]]:
    """Find contiguous True segments in a 1D boolean mask."""
    segments: list[tuple[int, int]] = []
    in_seg = False
    start = 0
    for idx, val in enumerate(mask):
        if val and not in_seg:
            in_seg = True
            start = idx
        elif not val and in_seg:
            in_seg = False
            if idx - start >= min_len:
                segments.append((start, idx))
    if in_seg and len(mask) - start >= min_len:
        segments.append((start, len(mask)))
    return segments


def _segment_grid_cards(page_img: Image.Image) -> list[Image.Image]:
    """Segment a rasterized SEC ID-card page into individual card images (up to 3x3)."""
    gray = np.asarray(page_img.convert("L"))
    non_white = gray < 245

    row_has_content = non_white.mean(axis=1) > 0.02
    row_bands = _find_contiguous_segments(row_has_content, min_len=150)

    cards: list[Image.Image] = []
    for y1, y2 in row_bands:
        band = non_white[y1:y2, :]
        col_has_content = band.mean(axis=0) > 0.02
        col_bands = _find_contiguous_segments(col_has_content, min_len=120)
        for x1, x2 in col_bands:
            cards.append(page_img.crop((x1, y1, x2, y2)))

    return cards if cards else [page_img]


def _is_back_card(card_text_lower: str) -> bool:
    back_markers = ("transferable", "if found", "validity", "return")
    has_back_marker = any(m in card_text_lower for m in back_markers)
    has_front_marker = "student id" in card_text_lower or "reg. no" in card_text_lower
    return has_back_marker and not has_front_marker


def _crop_portrait_frame(card_img: Image.Image) -> Image.Image:
    """Detect the dark-bordered portrait frame in the upper-middle card region, with fixed fallback."""
    w, h = card_img.size
    sx1, sy1, sx2, sy2 = int(w * 0.15), int(h * 0.24), int(w * 0.85), int(h * 0.60)
    region = np.asarray(card_img.crop((sx1, sy1, sx2, sy2)).convert("L"))
    dark = region < 90

    rh, rw = dark.shape
    row_lines = np.where(dark.mean(axis=1) > 0.35)[0]
    col_lines = np.where(dark.mean(axis=0) > 0.35)[0]

    top_candidates = row_lines[row_lines < rh * 0.45]
    bot_candidates = row_lines[row_lines > rh * 0.55]
    left_candidates = col_lines[col_lines < rw * 0.45]
    right_candidates = col_lines[col_lines > rw * 0.55]

    if (
        len(top_candidates) > 0
        and len(bot_candidates) > 0
        and len(left_candidates) > 0
        and len(right_candidates) > 0
    ):
        top_y = int(top_candidates[0])
        bot_y = int(bot_candidates[-1])
        left_x = int(left_candidates[0])
        right_x = int(right_candidates[-1])
        box_w = right_x - left_x
        box_h = bot_y - top_y
        if box_w >= 40 and box_h >= 40 and 0.55 <= (box_w / box_h) <= 1.35:
            inset = 3
            return card_img.crop((
                sx1 + left_x + inset,
                sy1 + top_y + inset,
                sx1 + right_x - inset,
                sy1 + bot_y - inset,
            ))

    return card_img.crop((int(w * 0.24), int(h * 0.27), int(w * 0.76), int(h * 0.50)))


def _parse_sec_card(card_img: Image.Image, previews_dir: Path) -> PreviewCandidate | None:
    """Parse a single SEC front ID-card image; return None if it is a back-side card."""
    w, h = card_img.size

    # Quick OCR on full card or middle-bottom to check back-side markers
    body_crop = card_img.crop((0, int(h * 0.48), w, int(h * 0.90)))
    body_text = pytesseract.image_to_string(body_crop, config="--psm 6").strip()

    if _is_back_card(body_text.lower()):
        return None

    # Also check top header if body_text was ambiguous
    if "reg" not in body_text.lower() and "dept" not in body_text.lower():
        full_text = pytesseract.image_to_string(card_img, config="--psm 6").strip()
        if _is_back_card(full_text.lower()):
            return None

    # Crop portrait from detected dark-bordered frame (or fixed fallback)
    portrait_crop = _crop_portrait_frame(card_img)
    preview_url = _save_pil_preview(portrait_crop, previews_dir)

    # OCR bottom blue Session bar with inverted grayscale thresholding
    session_crop = card_img.crop((0, int(h * 0.88), w, h)).convert("L")
    inv_arr = 255 - np.asarray(session_crop)
    thresh_arr = np.where(inv_arr > 120, 255, 0).astype(np.uint8)
    session_img = Image.fromarray(thresh_arr)
    session_text = pytesseract.image_to_string(session_img, config="--psm 7").strip()

    # Extract fields
    reg_match = REG_10_PATTERN.search(body_text)
    reg_no = reg_match.group(1) if reg_match else ""

    dept_match = DEPT_PATTERN.search(body_text)
    dept = dept_match.group(1).strip().upper() if dept_match else ""

    session_match = SESSION_PATTERN.search(session_text) or SESSION_PATTERN.search(body_text)
    batch_name = session_match.group(1).replace(" ", "").replace("–", "-") if session_match else ""

    # Official name: clean line immediately above Dept.
    lines = [ln.strip() for ln in body_text.splitlines() if ln.strip()]
    official_name = ""
    for idx, ln in enumerate(lines):
        if "dept" in ln.lower() and idx > 0:
            official_name = re.sub(r"[^A-Za-z.\-\s]", "", lines[idx - 1]).strip()
            break
    if not official_name and lines:
        for ln in lines:
            if not any(k in ln.lower() for k in ("dept", "reg", "blood", "phone")):
                cleaned = re.sub(r"[^A-Za-z.\-\s]", "", ln).strip()
                if len(cleaned) >= 3:
                    official_name = cleaned
                    break

    warnings: list[str] = []
    score = 1.0
    if not reg_no:
        warnings.append("Missing or unreadable registration number")
        score -= 0.4
    if not official_name:
        warnings.append("Missing or unreadable student name")
        score -= 0.3
    if not dept:
        warnings.append("Missing department")
        score -= 0.1
    if not batch_name:
        warnings.append("Missing batch/session")
        score -= 0.1
    if not preview_url:
        warnings.append("No usable ID-card portrait found")
        score -= 0.1

    return PreviewCandidate(
        registration_no=reg_no,
        official_name=official_name,
        department=dept,
        batch_name=batch_name,
        id_photo_preview_url=preview_url,
        confidence=max(0.0, round(score, 2)),
        warnings=warnings,
        is_duplicate=False,
        duplicate_source=None,
    )


def preview_pdf(file_bytes: bytes, db: Session, media_root: str) -> PdfPreviewResponse:
    """Parse batch ID-card PDF using PyMuPDF first, with SEC 3x3 grid Tesseract OCR fallback."""
    previews_dir, _ = _ensure_media_dirs(media_root)
    doc = pymupdf.open(stream=file_bytes, filetype="pdf")

    existing_regs = {row[0] for row in db.query(Student.registration_no).all()}
    seen_in_pdf: set[str] = set()
    candidates: list[PreviewCandidate] = []
    tesseract_ready = _configure_tesseract()

    for page_index in range(len(doc)):
        page = doc[page_index]
        text = page.get_text("text").strip()

        if len(text) >= 15:
            # Digital/synthetic PDF path
            reg_no, name, dept, batch_name, warnings, confidence = _extract_digital_fields(text)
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

            page_candidates = [
                PreviewCandidate(
                    registration_no=reg_no,
                    official_name=name,
                    department=dept,
                    batch_name=batch_name,
                    id_photo_preview_url=preview_url,
                    confidence=confidence,
                    warnings=warnings,
                )
            ]
        else:
            # Rasterized SEC grid PDF path
            if not tesseract_ready:
                page_candidates = [
                    PreviewCandidate(
                        registration_no="",
                        official_name="",
                        department="",
                        batch_name="",
                        id_photo_preview_url=None,
                        confidence=0.0,
                        warnings=["Tesseract OCR binary not installed; scanned page could not be OCR'd"],
                    )
                ]
            else:
                pix = page.get_pixmap(dpi=250)
                page_img = Image.open(io.BytesIO(pix.tobytes("png"))).convert("RGB")
                card_images = _segment_grid_cards(page_img)
                page_candidates = []
                for card_img in card_images:
                    parsed = _parse_sec_card(card_img, previews_dir)
                    if parsed is not None:
                        page_candidates.append(parsed)

        for cand in page_candidates:
            if cand.registration_no:
                if cand.registration_no in seen_in_pdf:
                    cand.is_duplicate = True
                    cand.duplicate_source = "pdf"
                elif cand.registration_no in existing_regs:
                    cand.is_duplicate = True
                    cand.duplicate_source = "database"
                seen_in_pdf.add(cand.registration_no)
            candidates.append(cand)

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
                auto_enroll_student_in_batch_courses(db, batch.batch_id, existing.student_id)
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
        db.flush()
        auto_enroll_student_in_batch_courses(db, batch.batch_id, student.student_id)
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
    db.flush()
    auto_enroll_student_in_batch_courses(db, batch_id, student.student_id)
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


def delete_batch_student(
    batch_id: int,
    student_id: int,
    db: Session,
) -> tuple[bool, str | None]:
    """Hard-delete a student from a batch if they have no attendance records."""
    student = (
        db.query(Student)
        .filter(Student.student_id == student_id, Student.batch_id == batch_id)
        .first()
    )
    if student is None:
        return False, "not_found"

    has_attendance = (
        db.query(AttendanceRecord.record_id)
        .filter(AttendanceRecord.student_id == student_id)
        .first()
    )
    if has_attendance is not None:
        return False, "has_attendance"

    photo_path = student.id_photo_path
    db.query(CourseRoster).filter(CourseRoster.student_id == student_id).delete()
    db.query(FaceTemplate).filter(FaceTemplate.student_id == student_id).delete()
    db.delete(student)
    db.commit()

    if photo_path:
        try:
            Path(photo_path).unlink(missing_ok=True)
        except OSError:
            pass

    return True, None
