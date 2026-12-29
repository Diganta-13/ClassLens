from datetime import date
from typing import Literal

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
    id_photo_url: str | None = None
    effective_from: str
    status: str


class StudentLookupResponse(BaseModel):
    student_id: int
    registration_no: str
    official_name: str
    department: str
    batch_name: str
    batch_id: int
    id_photo_url: str | None = None
    verification_status: str


class AddRosterStudentRequest(BaseModel):
    registration_no: str
    effective_from: date | None = None

    @field_validator("registration_no")
    @classmethod
    def reg_must_not_be_blank(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Registration number must not be blank")
        return cleaned


class UpdateRosterStatusRequest(BaseModel):
    status: Literal["active", "dropped"]
