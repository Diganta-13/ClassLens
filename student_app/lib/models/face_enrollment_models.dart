class FaceEnrollmentResult {
  final bool enrolled;
  final int selectedFrames;
  final String modelVersion;

  const FaceEnrollmentResult({
    required this.enrolled,
    required this.selectedFrames,
    required this.modelVersion,
  });

  factory FaceEnrollmentResult.fromJson(Map<String, dynamic> json) {
    return FaceEnrollmentResult(
      enrolled: json['enrolled'] as bool,
      selectedFrames: json['selected_frames'] as int,
      modelVersion: json['model_version'] as String,
    );
  }
}
