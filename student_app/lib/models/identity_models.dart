class StudentLookupResult {
  final int studentId;
  final String registrationNo;
  final String officialName;
  final bool hasIdPhoto;
  final String verificationStatus;

  const StudentLookupResult({
    required this.studentId,
    required this.registrationNo,
    required this.officialName,
    required this.hasIdPhoto,
    required this.verificationStatus,
  });

  bool get isVerified => verificationStatus.toLowerCase() == 'verified';

  bool get isPendingReview =>
      verificationStatus.toLowerCase() == 'pending_review';

  bool get requiresManualTeacherReview => !hasIdPhoto;

  factory StudentLookupResult.fromJson(Map<String, dynamic> json) {
    return StudentLookupResult(
      studentId: json['student_id'] as int,
      registrationNo: json['registration_no'] as String,
      officialName: json['official_name'] as String,
      hasIdPhoto: json['has_id_photo'] as bool,
      verificationStatus: json['verification_status'] as String,
    );
  }
}

class IdentityVerificationResult {
  final String status;
  final double? similarityScore;
  final String detail;

  const IdentityVerificationResult({
    required this.status,
    this.similarityScore,
    required this.detail,
  });

  bool get isVerified => status.toLowerCase() == 'verified';

  bool get isPendingReview => status.toLowerCase() == 'pending_review';

  bool get isRejected => status.toLowerCase() == 'rejected';

  factory IdentityVerificationResult.fromJson(Map<String, dynamic> json) {
    return IdentityVerificationResult(
      status: json['status'] as String,
      similarityScore: (json['similarity_score'] as num?)?.toDouble(),
      detail: json['detail'] as String,
    );
  }
}
