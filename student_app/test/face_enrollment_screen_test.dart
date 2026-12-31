import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:student_app/screens/face_enrollment_screen.dart';
import 'package:student_app/services/api_service.dart';
import 'package:student_app/services/face_enrollment_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-student-token';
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
    final service = FaceEnrollmentService(
      apiService: _FakeApiService(),
      client: MockClient((_) async => http.Response('{}', 200)),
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
      'FaceEnrollmentScreen shows hands-free 4-step KYC UI with no manual capture button',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('classlens_enroll_ui_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final service = FaceEnrollmentService(
      apiService: _FakeApiService(),
      client: MockClient((_) async => http.Response('{}', 200)),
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

    expect(find.text('Step 1/4'), findsOneWidget);
    expect(find.text('Look straight at the camera'), findsWidgets);
    expect(find.textContaining('Capture Pose'), findsNothing);
    expect(find.byTooltip('Restart enrollment'), findsOneWidget);
    expect(
      find.text('Follow the 4 prompts above — 6 frames are captured automatically.'),
      findsOneWidget,
    );
  });
}
