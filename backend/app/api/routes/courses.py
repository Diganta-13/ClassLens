from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.orm import Session

from app.api.deps import require_role
from app.db.session import get_db
from app.models.models import User
from app.schemas.courses import (
    AddRosterStudentRequest,
    CourseCreateRequest,
    CourseCreateResponse,
    CourseListItem,
    CourseRosterStudent,
    StudentLookupResponse,
    UpdateRosterStatusRequest,
)
from app.services import course_service

router = APIRouter(prefix="/courses", tags=["courses"])
students_router = APIRouter(prefix="/students", tags=["students"])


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


@router.post(
    "/{course_id}/roster",
    response_model=CourseRosterStudent,
    status_code=status.HTTP_201_CREATED,
)
def add_roster_student(
    course_id: int,
    payload: AddRosterStudentRequest,
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> CourseRosterStudent:
    return course_service.add_student_to_course_roster(
        db=db,
        teacher=current_user,
        course_id=course_id,
        payload=payload,
    )


@router.patch(
    "/{course_id}/roster/{student_id}",
    response_model=CourseRosterStudent,
)
def update_roster_status(
    course_id: int,
    student_id: int,
    payload: UpdateRosterStatusRequest,
    current_user: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> CourseRosterStudent:
    return course_service.update_roster_student_status(
        db=db,
        teacher=current_user,
        course_id=course_id,
        student_id=student_id,
        payload=payload,
    )


@students_router.get("/lookup", response_model=StudentLookupResponse)
def lookup_student(
    registration_no: str = Query(...),
    _: User = Depends(require_role("teacher")),
    db: Session = Depends(get_db),
) -> StudentLookupResponse:
    return course_service.lookup_student_by_registration_no(
        db=db,
        registration_no=registration_no,
    )
