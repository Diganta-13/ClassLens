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
import 'package:student_app/services/liveness_state_machine.dart';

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
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}frame_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    file.writeAsBytesSync(const [1, 2, 3]);
    return [file.path];
  }

  test('LivenessStateMachine completes 4-step sequence cleanly', () {
    final sm = LivenessStateMachine();
    final t0 = DateTime(2026, 12, 30, 12, 0, 0);

    // 0 faces warning
    final noFace = sm.processFrame(DetectedFaceFrame(faceCount: 0, timestamp: t0));
    expect(noFace.statusMessage, 'Center your face in the frame');

    // >1 faces warning
    final multiFace = sm.processFrame(DetectedFaceFrame(faceCount: 2, timestamp: t0));
    expect(multiFace.statusMessage, 'Only one face allowed');

    // Step 1: hold straight >= 500ms
    final hold1 = sm.processFrame(DetectedFaceFrame(faceCount: 1, timestamp: t0));
    expect(hold1.step, LivenessStep.lookStraight);
    final step1Done = sm.processFrame(
      DetectedFaceFrame(
        faceCount: 1,
        timestamp: t0.add(const Duration(milliseconds: 600)),
      ),
    );
    expect(step1Done.stepJustCompleted, isTrue);
    expect(step1Done.shouldCapture, isTrue);
    expect(step1Done.step, LivenessStep.blink);

    // Step 2: blink open -> closed -> open
    sm.processFrame(DetectedFaceFrame(faceCount: 1, leftEyeOpenProb: 0.9, rightEyeOpenProb: 0.9, timestamp: t0));
    sm.processFrame(DetectedFaceFrame(faceCount: 1, leftEyeOpenProb: 0.1, rightEyeOpenProb: 0.1, timestamp: t0));
    final step2Done = sm.processFrame(
      DetectedFaceFrame(faceCount: 1, leftEyeOpenProb: 0.9, rightEyeOpenProb: 0.9, timestamp: t0),
    );
    expect(step2Done.stepJustCompleted, isTrue);
    expect(step2Done.step, LivenessStep.turnLeft);

    // Step 3: turn left (yaw > 15)
    final step3Done = sm.processFrame(
      DetectedFaceFrame(faceCount: 1, headEulerAngleY: 20, timestamp: t0),
    );
    expect(step3Done.stepJustCompleted, isTrue);
    expect(step3Done.shouldCapture, isTrue);
    expect(step3Done.step, LivenessStep.turnRight);

    // Step 4: turn right (yaw < -15)
    final step4Done = sm.processFrame(
      DetectedFaceFrame(faceCount: 1, headEulerAngleY: -20, timestamp: t0),
    );
    expect(step4Done.allCompleted, isTrue);
    expect(step4Done.shouldCapture, isTrue);
    expect(step4Done.step, LivenessStep.completed);
  });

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

  testWidgets('KYC camera screen shows 4-step UI with no manual capture button',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_cam_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async => http.Response('{}', 200)),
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

    expect(find.text('Step 1/4'), findsOneWidget);
    expect(find.text('Look straight at the camera'), findsWidgets);
    expect(find.textContaining('Capture Step'), findsNothing);
    expect(find.byTooltip('Restart liveness check'), findsOneWidget);
  });

  testWidgets(
      'fairness fallback button appears after timeout and submits liveness_passed=false',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_cam_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final service = _WidgetTestIdentityService(
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': 'pending_review',
            'similarity_score': null,
            'detail': 'Routed to teacher review.',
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
          fallbackDelay: const Duration(milliseconds: 50),
          testFrameCapture: () => createTempFrames(tempDir),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    final fallbackBtn = find.text('Having trouble? Request Teacher Review');
    expect(fallbackBtn, findsOneWidget);
    await tester.ensureVisible(fallbackBtn);
    await tester.tap(fallbackBtn);
    await tester.pumpAndSettle();

    expect(service.verifyCalls, 1);
    expect(service.lastLivenessPassed, isFalse);
    expect(find.text('Sent for Teacher Review'), findsOneWidget);
  });
}
