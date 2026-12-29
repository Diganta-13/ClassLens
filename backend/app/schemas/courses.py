from datetime import date

from pydantic import BaseModel, field_validator


class CourseCreateRequest(BaseModel):
    course_code: str
    course_name: str
    batch_id: int
    course_start_date: date

    @field_validator("course_code", "course_name")
    @classmethod
    def must_not_be_blank(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Field must not be blank")
        return cleaned


class CourseCreateResponse(BaseModel):
    course_id: int
    course_code: str
    course_name: str
    batch_id: int
    course_start_date: str
    enrolled_count: int


class CourseListItem(BaseModel):
    course_id: int
    course_code: str
    course_name: str
    batch_id: int
    course_start_date: str


class CourseRosterStudent(BaseModel):
    student_id: int
    registration_no: str
    official_name: str
    effective_from: str
    status: str
