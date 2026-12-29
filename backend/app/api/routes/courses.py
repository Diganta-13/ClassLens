from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.api.deps import require_role
from app.db.session import get_db
from app.models.models import User
from app.schemas.courses import (
    CourseCreateRequest,
    CourseCreateResponse,
    CourseListItem,
    CourseRosterStudent,
)
from app.services import course_service

router = APIRouter(prefix="/courses", tags=["courses"])


@router.post(
    "",
    response_model=CourseCreateResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_course(
    payload: CourseCreateRequest,
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> CourseCreateResponse:
    return course_service.create_course_with_full_batch_enrollment(
        db=db,
        teacher=current_user,
        payload=payload,
    )


@router.get("", response_model=list[CourseListItem])
def list_courses(
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> list[CourseListItem]:
    return course_service.list_teacher_courses(db=db, teacher=current_user)


@router.get("/{course_id}/roster", response_model=list[CourseRosterStudent])
def get_course_roster(
    course_id: int,
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> list[CourseRosterStudent]:
    return course_service.get_course_roster(
        db=db,
        teacher=current_user,
        course_id=course_id,
    )
