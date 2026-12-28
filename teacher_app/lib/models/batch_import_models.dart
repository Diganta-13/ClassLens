class ImportCandidate {
  final String registrationNo;
  final String officialName;
  final String department;
  final String batchName;
  final String? idPhotoPreviewUrl;
  final double confidence;
  final List<String> warnings;
  final bool isDuplicate;
  final String? duplicateSource;

  const ImportCandidate({
    required this.registrationNo,
    required this.officialName,
    required this.department,
    required this.batchName,
    this.idPhotoPreviewUrl,
    required this.confidence,
    this.warnings = const [],
    this.isDuplicate = false,
    this.duplicateSource,
  });

  bool get needsReview =>
      confidence < 0.8 || warnings.isNotEmpty || isDuplicate;

  factory ImportCandidate.fromJson(Map<String, dynamic> json) {
    return ImportCandidate(
      registrationNo: json['registration_no'] as String,
      officialName: json['official_name'] as String,
      department: json['department'] as String,
      batchName: json['batch_name'] as String,
      idPhotoPreviewUrl: json['id_photo_preview_url'] as String?,
      confidence: (json['confidence'] as num).toDouble(),
      warnings: List.unmodifiable(
        (json['warnings'] as List<dynamic>? ?? const [])
            .map((item) => item.toString()),
      ),
      isDuplicate: (json['is_duplicate'] as bool?) ?? false,
      duplicateSource: json['duplicate_source'] as String?,
    );
  }

  ImportCandidate copyWith({
    String? registrationNo,
    String? officialName,
    String? department,
    String? batchName,
    String? idPhotoPreviewUrl,
    double? confidence,
    List<String>? warnings,
    bool? isDuplicate,
    String? duplicateSource,
  }) {
    return ImportCandidate(
      registrationNo: registrationNo ?? this.registrationNo,
      officialName: officialName ?? this.officialName,
      department: department ?? this.department,
      batchName: batchName ?? this.batchName,
      idPhotoPreviewUrl: idPhotoPreviewUrl ?? this.idPhotoPreviewUrl,
      confidence: confidence ?? this.confidence,
      warnings: warnings != null ? List.unmodifiable(warnings) : this.warnings,
      isDuplicate: isDuplicate ?? this.isDuplicate,
      duplicateSource: duplicateSource ?? this.duplicateSource,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'registration_no': registrationNo,
      'official_name': officialName,
      'department': department,
      'batch_name': batchName,
      'id_photo_preview_url': idPhotoPreviewUrl,
      'confidence': confidence,
      'warnings': warnings,
      'is_duplicate': isDuplicate,
      'duplicate_source': duplicateSource,
    };
  }

  Map<String, dynamic> toConfirmJson() {
    return {
      'registration_no': registrationNo,
      'official_name': officialName,
      'id_photo_preview_url': idPhotoPreviewUrl,
    };
  }
}

class ConfirmImportResult {
  final int batchId;
  final int created;
  final int updated;
  final int skipped;

  const ConfirmImportResult({
    required this.batchId,
    required this.created,
    required this.updated,
    required this.skipped,
  });

  factory ConfirmImportResult.fromJson(Map<String, dynamic> json) {
    return ConfirmImportResult(
      batchId: json['batch_id'] as int,
      created: json['created'] as int,
      updated: json['updated'] as int,
      skipped: json['skipped'] as int,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'batch_id': batchId,
      'created': created,
      'updated': updated,
      'skipped': skipped,
    };
  }
}

class BatchSummary {
  final int batchId;
  final String department;
  final String batchName;
  final int studentCount;

  const BatchSummary({
    required this.batchId,
    required this.department,
    required this.batchName,
    required this.studentCount,
  });

  factory BatchSummary.fromJson(Map<String, dynamic> json) {
    return BatchSummary(
      batchId: json['batch_id'] as int,
      department: json['department'] as String,
      batchName: json['batch_name'] as String,
      studentCount: json['student_count'] as int,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'batch_id': batchId,
      'department': department,
      'batch_name': batchName,
      'student_count': studentCount,
    };
  }
}

class BatchStudent {
  final int studentId;
  final String registrationNo;
  final String officialName;
  final String? idPhotoUrl;
  final String verificationStatus;

  const BatchStudent({
    required this.studentId,
    required this.registrationNo,
    required this.officialName,
    this.idPhotoUrl,
    required this.verificationStatus,
  });

  factory BatchStudent.fromJson(Map<String, dynamic> json) {
    return BatchStudent(
      studentId: json['student_id'] as int,
      registrationNo: json['registration_no'] as String,
      officialName: json['official_name'] as String,
      idPhotoUrl: json['id_photo_url'] as String?,
      verificationStatus: json['verification_status'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'student_id': studentId,
      'registration_no': registrationNo,
      'official_name': officialName,
      'id_photo_url': idPhotoUrl,
      'verification_status': verificationStatus,
    };
  }
}
