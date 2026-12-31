import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:student_app/config/api_config.dart';
import 'package:student_app/models/face_enrollment_models.dart';
import 'package:student_app/screens/face_enrollment_screen.dart';
import 'package:student_app/services/api_service.dart';
import 'package:student_app/services/face_enrollment_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-student-token';
}

class _WidgetTestFaceEnrollmentService extends FaceEnrollmentService {
  final http.Client mockClient;
  int enrollCalls = 0;
  int? lastFrameCount;

  _WidgetTestFaceEnrollmentService({
    required super.apiService,
    required this.mockClient,
  }) : super(client: mockClient);

  @override
  Future<FaceEnrollmentResult> enrollFace({
    required List<String> framePaths,
  }) async {
    enrollCalls += 1;
    lastFrameCount = framePaths.length;

    final response = await mockClient.post(
      Uri.parse('${ApiConfig.studentsBaseUrl}/enroll-face'),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        (decoded['detail'] ?? 'Face enrollment failed').toString(),
        statusCode: response.statusCode,
      );
    }
    return FaceEnrollmentResult.fromJson(decoded);
  }
}

void main() {
  Future<List<String>> createTempFrames(Directory tempDir, int count) async {
    final paths = <String>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (var i = 1; i <= count; i++) {
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}pose_${stamp}_$i.jpg',
      );
      file.writeAsBytesSync(const [1, 2, 3]);
      paths.add(file.path);
    }
    return paths;
  }

  testWidgets('permission denied shows instructions and Retry Camera button',
      (WidgetTester tester) async {
    final service = _WidgetTestFaceEnrollmentService(
      apiService: _FakeApiService(),
      mockClient: MockClient((_) async => http.Response('{}', 200)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FaceEnrollmentScreen(
          faceEnrollmentService: service,
          simulatePermissionDenied: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Camera Permission Required'), findsOneWidget);
    expect(find.textContaining('Android Settings'), findsOneWidget);
    expect(find.text('Retry Camera'), findsOneWidget);
  });

  testWidgets(
      'successful enrollment shows completion card, selected frames count, and model version',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_enroll_ui_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestFaceEnrollmentService(
      apiService: _FakeApiService(),
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'enrolled': true,
            'selected_frames': 5,
            'model_version': 'inception_resnet_v1_vggface2',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FaceEnrollmentScreen(
          faceEnrollmentService: service,
          testFrameCapture: () => createTempFrames(tempDir, 6),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pose 1 of 6'), findsOneWidget);
    final captureButton = find.text('Capture Pose 1/6');
    await tester.ensureVisible(captureButton);
    await tester.pumpAndSettle();
    await tester.tap(captureButton);
    await tester.pumpAndSettle();

    expect(service.enrollCalls, 1);
    expect(service.lastFrameCount, 6);
    expect(find.text('Face Enrollment Complete'), findsOneWidget);
    expect(find.text('5 quality frames selected'), findsOneWidget);
    expect(
      find.text('Model: inception_resnet_v1_vggface2'),
      findsOneWidget,
    );
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('400 backend error displays inline error banner and Try Again',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_enroll_ui_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestFaceEnrollmentService(
      apiService: _FakeApiService(),
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Frames are too blurry. Improve lighting.'}),
          400,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FaceEnrollmentScreen(
          faceEnrollmentService: service,
          testFrameCapture: () => createTempFrames(tempDir, 6),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final captureButton = find.text('Capture Pose 1/6');
    await tester.ensureVisible(captureButton);
    await tester.pumpAndSettle();
    await tester.tap(captureButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Frames are too blurry. Improve lighting.'),
      findsOneWidget,
    );
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets('403 backend error displays inline error banner and Try Again',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_enroll_ui_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = _WidgetTestFaceEnrollmentService(
      apiService: _FakeApiService(),
      mockClient: MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Student identity is not verified yet.'}),
          403,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: FaceEnrollmentScreen(
          faceEnrollmentService: service,
          testFrameCapture: () => createTempFrames(tempDir, 6),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final captureButton = find.text('Capture Pose 1/6');
    await tester.ensureVisible(captureButton);
    await tester.pumpAndSettle();
    await tester.tap(captureButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Student identity is not verified yet.'),
      findsOneWidget,
    );
    expect(find.text('Try Again'), findsOneWidget);
  });
}
