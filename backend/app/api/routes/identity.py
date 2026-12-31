from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from sqlalchemy.orm import Session

from app.api.deps import require_role
from app.core.config import get_settings
from app.db.session import get_db
from app.models.models import Student, User
from app.schemas.identity import (
    FaceEnrollmentResponse,
    IdentityVerificationResponse,
    PublicStudentLookupResponse,
)
from app.services import enrollment_service
from app.services.face_service import (
    FaceEngine,
    FaceModelUnavailableError,
    cosine_similarity,
    evaluate_frame_quality,
    get_face_engine,
)

router = APIRouter(prefix="/students", tags=["identity"])


@router.get("/lookup/{registration_no}", response_model=PublicStudentLookupResponse)
def public_student_lookup(
    registration_no: str,
    db: Session = Depends(get_db),
) -> PublicStudentLookupResponse:
    """Public registration lookup returning minimal non-private student info."""
    reg_clean = registration_no.strip()
    student = db.query(Student).filter(Student.registration_no == reg_clean).first()
    if student is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Student not found",
        )
    return PublicStudentLookupResponse(
        student_id=student.student_id,
        registration_no=student.registration_no,
        official_name=student.official_name,
        has_id_photo=bool(student.id_photo_path and Path(student.id_photo_path).is_file()),
        verification_status=student.verification_status,
    )


@router.post("/verify-identity", response_model=IdentityVerificationResponse)
async def verify_student_identity(
    registration_no: str = Form(...),
    liveness_passed: bool = Form(...),
    frames: list[UploadFile] = File(...),
    db: Session = Depends(get_db),
    face_engine: FaceEngine = Depends(get_face_engine),
) -> IdentityVerificationResponse:
    """Verify student identity by comparing best live frame against stored ID-card portrait."""
    reg_clean = registration_no.strip()
    student = db.query(Student).filter(Student.registration_no == reg_clean).first()
    if student is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Student not found",
        )

    if not frames:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="At least one live frame is required",
        )

    frame_bytes_list: list[bytes] = []
    for upload in frames:
        content = await upload.read()
        if content:
            frame_bytes_list.append(content)
    if not frame_bytes_list:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded frames are empty or unreadable",
        )

    # Rule 1: Missing or unreadable ID photo -> pending_review
    if not student.id_photo_path or not Path(student.id_photo_path).is_file():
        student.verification_status = "pending_review"
        db.commit()
        return IdentityVerificationResponse(
            status="pending_review",
            similarity_score=None,
            detail="No ID photo on file; routed to teacher review.",
        )

    # Rule 2: Liveness failed -> pending_review
    if not liveness_passed:
        student.verification_status = "pending_review"
        db.commit()
        return IdentityVerificationResponse(
            status="pending_review",
            similarity_score=None,
            detail="Liveness check did not pass; routed to teacher review.",
        )

    # Select best-quality live frame (blur + brightness)
    scored_frames: list[tuple[float, bytes]] = []
    for raw in frame_bytes_list:
        try:
            q = evaluate_frame_quality(raw)
            scored_frames.append((q.blur_score, raw))
        except Exception:
            continue

    if not scored_frames:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded frames are empty or unreadable",
        )

    scored_frames.sort(key=lambda item: item[0], reverse=True)
    best_live_bytes = scored_frames[0][1]

    try:
        id_bytes = Path(student.id_photo_path).read_bytes()
        id_face = face_engine.detect_and_align_face(id_bytes)
        if id_face is None:
            student.verification_status = "pending_review"
            db.commit()
            return IdentityVerificationResponse(
                status="pending_review",
                similarity_score=None,
                detail="No clear face detected in ID photo; routed to teacher review.",
            )

        live_face = face_engine.detect_and_align_face(best_live_bytes)
        if live_face is None:
            student.verification_status = "pending_review"
            db.commit()
            return IdentityVerificationResponse(
                status="pending_review",
                similarity_score=None,
                detail="No clear face detected in live frame; routed to teacher review.",
            )

        id_emb = face_engine.compute_embedding(id_face)
        live_emb = face_engine.compute_embedding(live_face)
    except FaceModelUnavailableError as exc:
        student.verification_status = "pending_review"
        db.commit()
        return IdentityVerificationResponse(
            status="pending_review",
            similarity_score=None,
            detail=f"Face verification model unavailable ({exc}); routed to teacher review.",
        )

    score = round(cosine_similarity(id_emb, live_emb), 4)
    settings = get_settings()

    if score >= settings.face_verify_threshold:
        student.verification_status = "verified"
        detail = "Identity verified."
    elif score >= settings.face_review_threshold:
        student.verification_status = "pending_review"
        detail = "Borderline match; routed to teacher review."
    else:
        student.verification_status = "rejected"
        detail = "Face did not match ID photo. Please retry or request teacher review."

    db.commit()
    return IdentityVerificationResponse(
        status=student.verification_status,  # type: ignore[arg-type]
        similarity_score=score,
        detail=detail,
    )


@router.post("/enroll-face", response_model=FaceEnrollmentResponse)
async def enroll_student_face(
    frames: list[UploadFile] = File(...),
    current_user: User = Depends(require_role("student")),
    db: Session = Depends(get_db),
    face_engine: FaceEngine = Depends(get_face_engine),
) -> FaceEnrollmentResponse:
    """Enroll a verified student's live face template (5-8 quality-selected frames)."""
    raw_frames: list[bytes] = []
    for upload in frames:
        raw_frames.append(await upload.read())

    return enrollment_service.enroll_student_face(
        db=db,
        current_user=current_user,
        frame_bytes_list=raw_frames,
        face_engine=face_engine,
    )
