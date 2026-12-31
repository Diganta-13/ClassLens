import json

import numpy as np
from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.models.models import FaceTemplate, Student, User
from app.schemas.identity import FaceEnrollmentResponse
from app.services.face_service import (
    FaceEngine,
    FaceModelUnavailableError,
    cosine_similarity,
    evaluate_frame_quality,
)

MODEL_VERSION = "inception_resnet_v1_vggface2"
MIN_FRAMES = 5
MAX_FRAMES = 8


def _select_diverse_frames(
    candidates: list[tuple[float, list[float]]],
    min_count: int = MIN_FRAMES,
    max_count: int = MAX_FRAMES,
    dup_similarity: float = 0.995,
) -> list[list[float]]:
    """Select up to max_count diverse, highest-quality embeddings."""
    ranked = sorted(candidates, key=lambda item: item[0], reverse=True)
    if len(ranked) <= max_count:
        return [emb for _, emb in ranked]

    selected: list[list[float]] = []
    skipped: list[list[float]] = []

    for _, emb in ranked:
        if len(selected) >= max_count:
            break
        if any(cosine_similarity(emb, existing) > dup_similarity for existing in selected):
            skipped.append(emb)
            continue
        selected.append(emb)

    # Backfill if diversity filter left fewer than min_count frames
    for emb in skipped:
        if len(selected) >= min_count:
            break
        selected.append(emb)

    return selected


def enroll_student_face(
    db: Session,
    current_user: User,
    frame_bytes_list: list[bytes],
    face_engine: FaceEngine,
) -> FaceEnrollmentResponse:
    """Select 5-8 diverse live frames, compute unit-norm centroid, and upsert FaceTemplate."""
    student = (
        db.query(Student)
        .filter(Student.user_id == current_user.user_id)
        .first()
    )
    if student is None or student.verification_status != "verified":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only verified student accounts can enroll a face template",
        )

    if len(frame_bytes_list) < MIN_FRAMES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"At least {MIN_FRAMES} live frames are required for enrollment",
        )

    usable_candidates: list[tuple[float, list[float]]] = []
    for raw in frame_bytes_list:
        if not raw:
            continue
        try:
            quality = evaluate_frame_quality(raw)
        except Exception:
            continue
        if not quality.is_acceptable:
            continue

        try:
            aligned = face_engine.detect_and_align_face(raw)
            if aligned is None:
                continue
            emb = face_engine.compute_embedding(aligned)
        except FaceModelUnavailableError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=str(exc),
            ) from exc

        # Quality score favors sharper, evenly exposed frames
        brightness_penalty = abs(quality.brightness - 128.0) * 0.2
        score = quality.blur_score - brightness_penalty
        usable_candidates.append((score, emb))

    if len(usable_candidates) < MIN_FRAMES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"Only {len(usable_candidates)} usable face frame(s) detected; "
                f"at least {MIN_FRAMES} clear single-face frames are required"
            ),
        )

    selected_embeddings = _select_diverse_frames(usable_candidates)

    # Compute L2-normalized centroid embedding
    matrix = np.asarray(selected_embeddings, dtype=np.float32)
    centroid = matrix.mean(axis=0)
    norm = float(np.linalg.norm(centroid))
    if norm == 0.0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Could not compute a valid face template from submitted frames",
        )
    centroid = centroid / norm

    # Consistency sanity check across selected frames
    settings = get_settings()
    for emb in selected_embeddings:
        if cosine_similarity(emb, centroid) < settings.face_review_threshold:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Submitted frames appear inconsistent (mixed faces detected). Please retry.",
            )

    embedding_json = json.dumps([float(x) for x in centroid])
    existing = (
        db.query(FaceTemplate)
        .filter(FaceTemplate.student_id == student.student_id)
        .first()
    )
    if existing is not None:
        existing.embedding_json = embedding_json
        existing.model_version = MODEL_VERSION
    else:
        db.add(
            FaceTemplate(
                student_id=student.student_id,
                embedding_json=embedding_json,
                model_version=MODEL_VERSION,
            )
        )
    db.commit()

    return FaceEnrollmentResponse(
        enrolled=True,
        selected_frames=len(selected_embeddings),
        model_version=MODEL_VERSION,
    )
