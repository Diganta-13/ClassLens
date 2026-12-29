from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from app.models.models import Batch, Course, CourseRoster, Student, User
from app.schemas.courses import (
    CourseCreateRequest,
    CourseCreateResponse,
    CourseListItem,
    CourseRosterStudent,
)


def create_course_with_full_batch_enrollment(
    db: Session,
    teacher: User,
    payload: CourseCreateRequest,
) -> CourseCreateResponse:
    """Create a course and auto-enroll all students in the selected batch in one transaction."""
    batch = db.query(Batch).filter(Batch.batch_id == payload.batch_id).first()
    if batch is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Batch not found",
        )

    course = Course(
        course_code=payload.course_code,
        course_name=payload.course_name,
        teacher_id=teacher.user_id,
        batch_id=payload.batch_id,
        course_start_date=payload.course_start_date,
    )
    db.add(course)
    db.flush()

    students = (
        db.query(Student)
        .filter(Student.batch_id == payload.batch_id)
        .order_by(Student.registration_no)
        .all()
    )

    enrolled_count = 0
    for student in students:
        roster_row = CourseRoster(
            course_id=course.course_id,
            student_id=student.student_id,
            effective_from=course.course_start_date,
            status="active",
        )
        db.add(roster_row)
        enrolled_count += 1

    db.commit()
    db.refresh(course)

    return CourseCreateResponse(
        course_id=course.course_id,
        course_code=course.course_code,
        course_name=course.course_name,
        batch_id=course.batch_id,
        course_start_date=course.course_start_date.isoformat(),
        enrolled_count=enrolled_count,
    )


def list_teacher_courses(db: Session, teacher: User) -> list[CourseListItem]:
    """Return courses owned by the given teacher, newest first."""
    courses = (
        db.query(Course)
        .filter(Course.teacher_id == teacher.user_id)
        .order_by(Course.created_at.desc(), Course.course_id.desc())
        .all()
    )
    return [
        CourseListItem(
            course_id=c.course_id,
            course_code=c.course_code,
            course_name=c.course_name,
            batch_id=c.batch_id,
            course_start_date=c.course_start_date.isoformat(),
        )
        for c in courses
    ]


def get_course_roster(
    db: Session,
    teacher: User,
    course_id: int,
) -> list[CourseRosterStudent]:
    """Return roster students for a course owned by the teacher, ordered by registration_no."""
    course = db.query(Course).filter(Course.course_id == course_id).first()
    if course is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Course not found",
        )
    if course.teacher_id != teacher.user_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Not authorized to view this course roster",
        )

    rows = (
        db.query(CourseRoster, Student)
        .join(Student, Student.student_id == CourseRoster.student_id)
        .filter(CourseRoster.course_id == course_id)
        .order_by(Student.registration_no.asc())
        .all()
    )
    return [
        CourseRosterStudent(
            student_id=student.student_id,
            registration_no=student.registration_no,
            official_name=student.official_name,
            effective_from=roster.effective_from.isoformat(),
            status=roster.status,
        )
        for roster, student in rows
    ]


def auto_enroll_student_in_batch_courses(
    db: Session,
    batch_id: int,
    student_id: int,
) -> int:
    """Enroll a student into all existing courses for a batch within the caller's transaction."""
    courses = db.query(Course).filter(Course.batch_id == batch_id).all()
    if not courses:
        return 0

    existing_course_ids = {
        row[0]
        for row in db.query(CourseRoster.course_id)
        .filter(CourseRoster.student_id == student_id)
        .all()
    }

    added = 0
    for course in courses:
        if course.course_id in existing_course_ids:
            continue
        db.add(
            CourseRoster(
                course_id=course.course_id,
                student_id=student_id,
                effective_from=course.course_start_date,
                status="active",
            )
        )
        added += 1

    return added
