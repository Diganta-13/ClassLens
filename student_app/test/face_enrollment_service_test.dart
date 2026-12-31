import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_app/config/api_config.dart';
import 'package:student_app/models/face_enrollment_models.dart';
import 'package:student_app/services/api_service.dart';
import 'package:student_app/services/face_enrollment_service.dart';

class _FakeApiService extends ApiService {
  String? token;

  _FakeApiService({this.token});

  @override
  Future<String?> getToken() async => token;
}

void main() {
  Future<List<String>> createTempFrames(int count) async {
    final tempDir = await Directory.systemTemp.createTemp('classlens_enroll_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final paths = <String>[];
    for (var i = 1; i <= count; i++) {
      final file = File('${tempDir.path}${Platform.pathSeparator}f$i.jpg');
      await file.writeAsBytes(const [1, 2, 3]);
      paths.add(file.path);
    }
    return paths;
  }

  group('FaceEnrollmentResult model', () {
    test('fromJson parses enrolled, selected_frames, and model_version', () {
      final result = FaceEnrollmentResult.fromJson({
        'enrolled': true,
        'selected_frames': 6,
        'model_version': 'inception_resnet_v1_vggface2',
      });

      expect(result.enrolled, isTrue);
      expect(result.selectedFrames, 6);
      expect(result.modelVersion, 'inception_resnet_v1_vggface2');
    });
  });

  group('FaceEnrollmentService.enrollFace', () {
    test('throws ArgumentError when fewer than minFrames are passed', () async {
      final service = FaceEnrollmentService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: MockClient((_) async => http.Response('{}', 200)),
      );

      await expectLater(
        service.enrollFace(framePaths: const ['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg']),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('throws 401 ApiException when JWT token is missing or empty',
        () async {
      var requestCalled = false;
      final frames = await createTempFrames(FaceEnrollmentService.minFrames);
      final service = FaceEnrollmentService(
        apiService: _FakeApiService(token: ''),
        client: MockClient((_) async {
          requestCalled = true;
          return http.Response('{}', 200);
        }),
      );

      await expectLater(
        service.enrollFace(framePaths: frames),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having(
                (e) => e.message,
                'message',
                'Not authenticated. Please sign in again.',
              ),
        ),
      );
      expect(requestCalled, isFalse);
    });

    test('sends authorized multipart frames and parses 200 response', () async {
      final frames = await createTempFrames(FaceEnrollmentService.minFrames);
      late http.Request captured;

      final service = FaceEnrollmentService(
        apiService: _FakeApiService(token: 'student-jwt'),
        client: MockClient((request) async {
          captured = request;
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

      final result = await service.enrollFace(framePaths: frames);

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        '${ApiConfig.studentsBaseUrl}/enroll-face',
      );
      expect(
        captured.headers['Authorization'] ?? captured.headers['authorization'],
        'Bearer student-jwt',
      );
      expect(
        captured.headers['content-type'] ?? captured.headers['Content-Type'],
        contains('multipart/form-data'),
      );
      expect(
        captured.body,
        contains('name="${FaceEnrollmentService.framesFieldName}"'),
      );
      for (var i = 1; i <= FaceEnrollmentService.minFrames; i++) {
        expect(captured.body, contains('filename="f$i.jpg"'));
      }

      expect(result.enrolled, isTrue);
      expect(result.selectedFrames, 5);
      expect(result.modelVersion, 'inception_resnet_v1_vggface2');
    });

    test('maps 400 and 403 FastAPI detail errors to ApiException', () async {
      final frames = await createTempFrames(FaceEnrollmentService.minFrames);

      final badRequestService = FaceEnrollmentService(
        apiService: _FakeApiService(token: 'student-jwt'),
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({'detail': 'Not enough clear frames detected.'}),
            400,
          );
        }),
      );

      await expectLater(
        badRequestService.enrollFace(framePaths: frames),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having(
                (e) => e.message,
                'message',
                'Not enough clear frames detected.',
              ),
        ),
      );

      final forbiddenService = FaceEnrollmentService(
        apiService: _FakeApiService(token: 'student-jwt'),
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({'detail': 'Student identity is not yet verified.'}),
            403,
          );
        }),
      );

      await expectLater(
        forbiddenService.enrollFace(framePaths: frames),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having(
                (e) => e.message,
                'message',
                'Student identity is not yet verified.',
              ),
        ),
      );
    });
  });
}
