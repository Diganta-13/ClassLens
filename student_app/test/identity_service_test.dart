import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_app/config/api_config.dart';
import 'package:student_app/models/identity_models.dart';
import 'package:student_app/services/api_service.dart';
import 'package:student_app/services/identity_service.dart';

void main() {
  group('ApiConfig Phase 4 URL helper', () {
    test('exposes studentsBaseUrl derived from baseUrl', () {
      expect(ApiConfig.studentsBaseUrl, '${ApiConfig.baseUrl}/api/v1/students');
    });
  });

  group('Identity models', () {
    test('StudentLookupResult parses verified student with ID photo', () {
      final result = StudentLookupResult.fromJson({
        'student_id': 7,
        'registration_no': '2021331001',
        'official_name': 'Alice Rahman',
        'has_id_photo': true,
        'verification_status': 'verified',
      });

      expect(result.studentId, 7);
      expect(result.registrationNo, '2021331001');
      expect(result.officialName, 'Alice Rahman');
      expect(result.hasIdPhoto, isTrue);
      expect(result.verificationStatus, 'verified');
      expect(result.isVerified, isTrue);
      expect(result.isPendingReview, isFalse);
      expect(result.requiresManualTeacherReview, isFalse);
    });

    test('StudentLookupResult flags manual review when hasIdPhoto is false', () {
      final result = StudentLookupResult.fromJson({
        'student_id': 8,
        'registration_no': '2021331002',
        'official_name': 'Bob Karim',
        'has_id_photo': false,
        'verification_status': 'pending_review',
      });

      expect(result.hasIdPhoto, isFalse);
      expect(result.isVerified, isFalse);
      expect(result.isPendingReview, isTrue);
      expect(result.requiresManualTeacherReview, isTrue);
    });

    test('IdentityVerificationResult parses verified, pending_review, rejected',
        () {
      final verified = IdentityVerificationResult.fromJson({
        'status': 'verified',
        'similarity_score': 0.86,
        'detail': 'Identity matched.',
      });
      expect(verified.isVerified, isTrue);
      expect(verified.isPendingReview, isFalse);
      expect(verified.isRejected, isFalse);
      expect(verified.similarityScore, 0.86);
      expect(verified.detail, 'Identity matched.');

      final pending = IdentityVerificationResult.fromJson({
        'status': 'pending_review',
        'similarity_score': null,
        'detail': 'No reference ID photo available.',
      });
      expect(pending.isVerified, isFalse);
      expect(pending.isPendingReview, isTrue);
      expect(pending.isRejected, isFalse);
      expect(pending.similarityScore, isNull);

      final rejected = IdentityVerificationResult.fromJson({
        'status': 'rejected',
        'similarity_score': 0.21,
        'detail': 'Face did not match ID photo.',
      });
      expect(rejected.isVerified, isFalse);
      expect(rejected.isPendingReview, isFalse);
      expect(rejected.isRejected, isTrue);
      expect(rejected.similarityScore, 0.21);
    });
  });

  group('IdentityService.lookupRegistration', () {
    test('throws ArgumentError for empty or blank registration number',
        () async {
      final service = IdentityService(
        client: MockClient((_) async => http.Response('{}', 200)),
      );

      await expectLater(
        service.lookupRegistration('   '),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('encodes registration number and parses 200 response', () async {
      late http.Request captured;
      final service = IdentityService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'student_id': 12,
              'registration_no': 'CSE 2021/01',
              'official_name': 'Nadia Islam',
              'has_id_photo': true,
              'verification_status': 'pending',
            }),
            200,
          );
        }),
      );

      final result = await service.lookupRegistration('  CSE 2021/01  ');

      expect(captured.method, 'GET');
      expect(
        captured.url.toString(),
        '${ApiConfig.studentsBaseUrl}/lookup/CSE%202021%2F01',
      );
      expect(result.studentId, 12);
      expect(result.officialName, 'Nadia Islam');
      expect(result.hasIdPhoto, isTrue);
    });

    test('maps 404 detail to ApiException', () async {
      final service = IdentityService(
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({'detail': 'Student registration number not found.'}),
            404,
          );
        }),
      );

      await expectLater(
        service.lookupRegistration('9999999999'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having(
                (e) => e.message,
                'message',
                'Student registration number not found.',
              ),
        ),
      );
    });
  });

  group('IdentityService.verifyIdentity', () {
    test('validates non-empty registration number and frame paths', () async {
      final service = IdentityService(
        client: MockClient((_) async => http.Response('{}', 200)),
      );

      await expectLater(
        service.verifyIdentity(
          registrationNo: '  ',
          framePaths: const ['/tmp/frame1.jpg'],
          livenessPassed: true,
        ),
        throwsA(isA<ArgumentError>()),
      );

      await expectLater(
        service.verifyIdentity(
          registrationNo: '2021331001',
          framePaths: const [],
          livenessPassed: true,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('sends multipart form-data with fields and frames and parses result',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('classlens_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final frame1 = File('${tempDir.path}${Platform.pathSeparator}f1.jpg');
      final frame2 = File('${tempDir.path}${Platform.pathSeparator}f2.jpg');
      await frame1.writeAsBytes(const [1, 2, 3]);
      await frame2.writeAsBytes(const [4, 5, 6]);

      late http.Request captured;
      final service = IdentityService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'status': 'verified',
              'similarity_score': 0.89,
              'detail': 'Identity verified.',
            }),
            200,
          );
        }),
      );

      final result = await service.verifyIdentity(
        registrationNo: ' 2021331001 ',
        framePaths: [frame1.path, frame2.path],
        livenessPassed: true,
      );

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        '${ApiConfig.studentsBaseUrl}/verify-identity',
      );
      expect(
        captured.headers['content-type'] ?? captured.headers['Content-Type'],
        contains('multipart/form-data'),
      );
      expect(captured.body, contains('name="registration_no"'));
      expect(captured.body, contains('2021331001'));
      expect(captured.body, contains('name="liveness_passed"'));
      expect(captured.body, contains('true'));
      expect(
        captured.body,
        contains('name="${IdentityService.framesFieldName}"'),
      );
      expect(captured.body, contains('filename="f1.jpg"'));
      expect(captured.body, contains('filename="f2.jpg"'));

      expect(result.isVerified, isTrue);
      expect(result.similarityScore, 0.89);
      expect(result.detail, 'Identity verified.');
    });

    test('maps 400 error detail to ApiException', () async {
      final tempDir = await Directory.systemTemp.createTemp('classlens_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final frame = File('${tempDir.path}${Platform.pathSeparator}f1.jpg');
      await frame.writeAsBytes(const [1, 2, 3]);

      final service = IdentityService(
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({'detail': 'No face detected in submitted frames.'}),
            400,
          );
        }),
      );

      await expectLater(
        service.verifyIdentity(
          registrationNo: '2021331001',
          framePaths: [frame.path],
          livenessPassed: false,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having(
                (e) => e.message,
                'message',
                'No face detected in submitted frames.',
              ),
        ),
      );
    });
  });
}
