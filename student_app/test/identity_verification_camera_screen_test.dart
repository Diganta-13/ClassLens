import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:student_app/config/api_config.dart';
import 'package:student_app/models/identity_models.dart';
import 'package:student_app/screens/identity_verification_camera_screen.dart';
import 'package:student_app/services/api_service.dart';
import 'package:student_app/services/identity_service.dart';

class _WidgetTestIdentityService extends IdentityService {
  final http.Client mockClient;
  int verifyCalls = 0;
  bool? lastLivenessPassed;
  int? lastFrameCount;

  _WidgetTestIdentityService({required this.mockClient})
      : super(client: mockClient);

  @override
  Future<IdentityVerificationResult> verifyIdentity({
    required String registrationNo,
    required List<String> framePaths,
    required bool livenessPassed,
  }) async {
    verifyCalls += 1;
    lastLivenessPassed = livenessPassed;
    lastFrameCount = framePaths.length;

    final response = await mockClient.post(
      Uri.parse('${ApiConfig.studentsBaseUrl}/verify-identity'),
      body: {
        'registration_no': registrationNo,
        'liveness_passed': livenessPassed.toString(),
      },
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        (decoded['detail'] ?? 'Verification failed').toString(),
        statusCode: response.statusCode,
      );
    }
    return IdentityVerificationResult.fromJson(decoded);
  }
}

void main() {
  const sampleStudent = StudentLookupResult(
    studentId: 1,
    registrationNo: '2022331001',
    officialName: 'Alice Rahman',
    hasIdPhoto: true,
    verificationStatus: 'pending',
  );

  Future<List<String>> createTempFrames(Directory tempDir) async {
    final paths = <String>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (var i = 1; i <= 3; i++) {
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}frame_${stamp}_$i.jpg',
      );
      file.writeAsBytesSync(const [1, 2, 3]);
      paths.add(file.path);
    }
    return paths;
  }

  testWidgets(
      'permission denied shows instructions, Retry Camera, and Teacher Manual Fallback',
      (WidgetTester tester) async {
    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async => http.Response('{}', 200)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: IdentityVerificationCameraScreen(
          student: sampleStudent,
          identityService: service,
          simulatePermissionDenied: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Camera Permission Required'), findsOneWidget);
    expect(find.textContaining('Android Settings'), findsOneWidget);
    expect(find.text('Retry Camera'), findsOneWidget);
    expect(find.textContaining('Teacher Manual Fallback'), findsOneWidget);
  });

  testWidgets('verified response displays Identity Verified and match score',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_cam_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': 'verified',
            'similarity_score': 0.89,
            'detail': 'Face matched official ID photo.',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: IdentityVerificationCameraScreen(
          student: sampleStudent,
          identityService: service,
          testFrameCapture: () => createTempFrames(tempDir),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final captureButton = find.text('Capture Step 1/3');
    await tester.ensureVisible(captureButton);
    await tester.pumpAndSettle();
    await tester.tap(captureButton);
    await tester.pumpAndSettle();

    expect(service.verifyCalls, 1);
    expect(service.lastLivenessPassed, isTrue);
    expect(service.lastFrameCount, 3);
    expect(find.text('Identity Verified'), findsOneWidget);
    expect(find.text('Match score: 89%'), findsOneWidget);
    expect(find.text('Face matched official ID photo.'), findsOneWidget);
    expect(find.text('Back to Sign In'), findsOneWidget);
  });

  testWidgets(
      'pending_review response displays Sent for Teacher Review message',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_cam_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': 'pending_review',
            'similarity_score': 0.62,
            'detail': 'Borderline match sent to teacher.',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: IdentityVerificationCameraScreen(
          student: sampleStudent,
          identityService: service,
          testFrameCapture: () => createTempFrames(tempDir),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final captureButton = find.text('Capture Step 1/3');
    await tester.ensureVisible(captureButton);
    await tester.pumpAndSettle();
    await tester.tap(captureButton);
    await tester.pumpAndSettle();

    expect(find.text('Sent for Teacher Review'), findsOneWidget);
    expect(find.text('Borderline match sent to teacher.'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets(
      'rejected response decrements retries and shows Retry Limit Reached at maxRetries',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_cam_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': 'rejected',
            'similarity_score': 0.25,
            'detail': 'Face did not match ID photo.',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: IdentityVerificationCameraScreen(
          student: sampleStudent,
          identityService: service,
          maxRetries: 2,
          testFrameCapture: () => createTempFrames(tempDir),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Attempt 1 of 2'), findsOneWidget);

    final firstCapture = find.text('Capture Step 1/3');
    await tester.ensureVisible(firstCapture);
    await tester.pumpAndSettle();
    await tester.tap(firstCapture);
    await tester.pumpAndSettle();

    expect(find.text('Verification Rejected'), findsOneWidget);
    expect(find.text('1 attempt remaining'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Attempt 2 of 2'), findsOneWidget);

    final secondCapture = find.text('Capture Step 1/3');
    await tester.ensureVisible(secondCapture);
    await tester.pumpAndSettle();
    await tester.tap(secondCapture);
    await tester.pumpAndSettle();

    expect(find.text('Verification Rejected'), findsOneWidget);
    expect(find.text('0 attempts remaining'), findsOneWidget);
    expect(find.textContaining('Retry Limit Reached'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
  });
}
