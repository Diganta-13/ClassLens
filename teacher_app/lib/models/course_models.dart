class CourseSummary {
  final int courseId;
  final String courseCode;
  final String courseName;
  final int batchId;
  final String courseStartDate;

  const CourseSummary({
    required this.courseId,
    required this.courseCode,
    required this.courseName,
    required this.batchId,
    required this.courseStartDate,
  });

  factory CourseSummary.fromJson(Map<String, dynamic> json) {
    return CourseSummary(
      courseId: json['course_id'] as int,
      courseCode: json['course_code'] as String,
      courseName: json['course_name'] as String,
      batchId: json['batch_id'] as int,
      courseStartDate: json['course_start_date'] as String,
    );
  }
}

class CreateCourseResult {
  final int courseId;
  final String courseCode;
  final String courseName;
  final int batchId;
  final String courseStartDate;
  final int enrolledCount;

  const CreateCourseResult({
    required this.courseId,
    required this.courseCode,
    required this.courseName,
    required this.batchId,
    required this.courseStartDate,
    required this.enrolledCount,
  });

  factory CreateCourseResult.fromJson(Map<String, dynamic> json) {
    return CreateCourseResult(
      courseId: json['course_id'] as int,
      courseCode: json['course_code'] as String,
      courseName: json['course_name'] as String,
      batchId: json['batch_id'] as int,
      courseStartDate: json['course_start_date'] as String,
      enrolledCount: json['enrolled_count'] as int,
    );
  }

  CourseSummary toCourseSummary() {
    return CourseSummary(
      courseId: courseId,
      courseCode: courseCode,
      courseName: courseName,
      batchId: batchId,
      courseStartDate: courseStartDate,
    );
  }
}

class RosterStudent {
  final int studentId;
  final String registrationNo;
  final String officialName;
  final String? idPhotoUrl;
  final String effectiveFrom;
  final String status;

  const RosterStudent({
    required this.studentId,
    required this.registrationNo,
    required this.officialName,
    this.idPhotoUrl,
    required this.effectiveFrom,
    required this.status,
  });

  factory RosterStudent.fromJson(Map<String, dynamic> json) {
    return RosterStudent(
      studentId: json['student_id'] as int,
      registrationNo: json['registration_no'] as String,
      officialName: json['official_name'] as String,
      idPhotoUrl: json['id_photo_url'] as String?,
      effectiveFrom: json['effective_from'] as String,
      status: json['status'] as String,
    );
  }
}

class StudentLookupResult {
  final int studentId;
  final String registrationNo;
  final String officialName;
  final String department;
  final String batchName;
  final int batchId;
  final String? idPhotoUrl;
  final String verificationStatus;

  const StudentLookupResult({
    required this.studentId,
    required this.registrationNo,
    required this.officialName,
    required this.department,
    required this.batchName,
    required this.batchId,
    this.idPhotoUrl,
    required this.verificationStatus,
  });

  factory StudentLookupResult.fromJson(Map<String, dynamic> json) {
    return StudentLookupResult(
      studentId: json['student_id'] as int,
      registrationNo: json['registration_no'] as String,
      officialName: json['official_name'] as String,
      department: json['department'] as String,
      batchName: json['batch_name'] as String,
      batchId: json['batch_id'] as int,
      idPhotoUrl: json['id_photo_url'] as String?,
      verificationStatus: json['verification_status'] as String,
    );
  }
}
