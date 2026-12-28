import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:teacher_app/config/api_config.dart';
import 'package:teacher_app/models/batch_import_models.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/batch_import_service.dart';

class _FakeApiService extends ApiService {
  String? token;

  _FakeApiService({this.token});

  @override
  Future<String?> getToken() async => token;
}

void main() {
  group('ApiConfig Phase 2 URL helpers', () {
    test('exposes importsBaseUrl and batchesBaseUrl derived from baseUrl', () {
      expect(ApiConfig.importsBaseUrl, '${ApiConfig.baseUrl}/api/v1/imports');
      expect(ApiConfig.batchesBaseUrl, '${ApiConfig.baseUrl}/api/v1/batches');
    });

    test('resolveMediaUrl keeps absolute http/https URLs unchanged', () {
      const httpUrl = 'http://cdn.example.com/photos/1.jpg';
      const httpsUrl = 'https://cdn.example.com/photos/2.png';

      expect(ApiConfig.resolveMediaUrl(httpUrl), httpUrl);
      expect(ApiConfig.resolveMediaUrl(httpsUrl), httpsUrl);
    });

    test('resolveMediaUrl joins relative paths cleanly with baseUrl', () {
      expect(
        ApiConfig.resolveMediaUrl('/api/v1/media/previews/a.jpg'),
        '${ApiConfig.baseUrl}/api/v1/media/previews/a.jpg',
      );
      expect(
        ApiConfig.resolveMediaUrl('api/v1/media/students/1/id-photo'),
        '${ApiConfig.baseUrl}/api/v1/media/students/1/id-photo',
      );
    });
  });

  group('ImportCandidate model', () {
    test('fromJson, toConfirmJson, and needsReview for clean candidate', () {
      final candidate = ImportCandidate.fromJson({
        'registration_no': '2021331001',
        'official_name': 'Alice Rahman',
        'department': 'CSE',
        'batch_name': '2021',
        'id_photo_preview_url': '/api/v1/media/previews/alice.jpg',
        'confidence': 1,
        'warnings': <String>[],
        'is_duplicate': false,
        'duplicate_source': null,
      });

      expect(candidate.registrationNo, '2021331001');
      expect(candidate.officialName, 'Alice Rahman');
      expect(candidate.department, 'CSE');
      expect(candidate.batchName, '2021');
      expect(candidate.idPhotoPreviewUrl, '/api/v1/media/previews/alice.jpg');
      expect(candidate.confidence, 1.0);
      expect(candidate.warnings, isEmpty);
      expect(candidate.isDuplicate, isFalse);
      expect(candidate.duplicateSource, isNull);
      expect(candidate.needsReview, isFalse);

      expect(candidate.toConfirmJson(), {
        'registration_no': '2021331001',
        'official_name': 'Alice Rahman',
        'id_photo_preview_url': '/api/v1/media/previews/alice.jpg',
      });
    });

    test('needsReview is true for low confidence, warnings, or duplicates', () {
      const base = ImportCandidate(
        registrationNo: '2021331002',
        officialName: 'Bob Karim',
        department: 'CSE',
        batchName: '2021',
        confidence: 0.95,
      );

      expect(base.needsReview, isFalse);
      expect(base.copyWith(confidence: 0.79).needsReview, isTrue);
      expect(base.copyWith(confidence: 0.8).needsReview, isFalse);
      expect(base.copyWith(warnings: ['Blurry photo']).needsReview, isTrue);
      expect(
        base
            .copyWith(isDuplicate: true, duplicateSource: 'database')
            .needsReview,
        isTrue,
      );
    });

    test('copyWith updates specified fields without mutating original', () {
      const original = ImportCandidate(
        registrationNo: '2021331003',
        officialName: 'Nadia Islam',
        department: 'CSE',
        batchName: '2021',
        idPhotoPreviewUrl: '/api/v1/media/previews/nadia.jpg',
        confidence: 0.88,
        warnings: ['Check spelling'],
        isDuplicate: false,
      );

      final updated = original.copyWith(
        officialName: 'Nadia Sultana',
        warnings: const [],
      );

      expect(original.officialName, 'Nadia Islam');
      expect(original.warnings, ['Check spelling']);
      expect(updated.officialName, 'Nadia Sultana');
      expect(updated.registrationNo, original.registrationNo);
      expect(updated.idPhotoPreviewUrl, original.idPhotoPreviewUrl);
      expect(updated.warnings, isEmpty);
      expect(updated.needsReview, isFalse);
    });
  });

  group('BatchImportService', () {
    test('throws 401 ApiException when token is missing', () async {
      var requestCalled = false;
      final client = MockClient((_) async {
        requestCalled = true;
        return http.Response('[]', 200);
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: null),
        client: client,
      );

      await expectLater(
        service.listBatches(),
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

    test('confirmPdfImport validates duplicateResolution before request', () async {
      var requestCalled = false;
      final client = MockClient((_) async {
        requestCalled = true;
        return http.Response('{}', 201);
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      await expectLater(
        service.confirmPdfImport(
          department: 'CSE',
          batchName: '2021',
          duplicateResolution: 'overwrite',
          students: const [],
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(requestCalled, isFalse);
    });

    test('confirmPdfImport sends contract JSON and parses result', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'batch_id': 7,
            'created': 12,
            'updated': 2,
            'skipped': 1,
          }),
          201,
        );
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final result = await service.confirmPdfImport(
        department: ' CSE ',
        batchName: ' 2021 ',
        duplicateResolution: 'update',
        students: const [
          ImportCandidate(
            registrationNo: '2021331001',
            officialName: 'Alice Rahman',
            department: 'CSE',
            batchName: '2021',
            idPhotoPreviewUrl: '/api/v1/media/previews/alice.jpg',
            confidence: 0.94,
          ),
        ],
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), '${ApiConfig.importsBaseUrl}/pdf/confirm');
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(captured.headers['Content-Type'], contains('application/json'));
      expect(jsonDecode(captured.body), {
        'department': 'CSE',
        'batch_name': '2021',
        'duplicate_resolution': 'update',
        'students': [
          {
            'registration_no': '2021331001',
            'official_name': 'Alice Rahman',
            'id_photo_preview_url': '/api/v1/media/previews/alice.jpg',
          },
        ],
      });

      expect(result.batchId, 7);
      expect(result.created, 12);
      expect(result.updated, 2);
      expect(result.skipped, 1);
    });

    test('listBatches fetches and parses batch summaries', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {
              'batch_id': 1,
              'department': 'CSE',
              'batch_name': '2021',
              'student_count': 45,
            },
            {
              'batch_id': 2,
              'department': 'EEE',
              'batch_name': '2022',
              'student_count': 38,
            },
          ]),
          200,
        );
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final batches = await service.listBatches();

      expect(captured.method, 'GET');
      expect(captured.url.toString(), ApiConfig.batchesBaseUrl);
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(batches, hasLength(2));
      expect(batches.first.batchId, 1);
      expect(batches.first.department, 'CSE');
      expect(batches.first.batchName, '2021');
      expect(batches.first.studentCount, 45);
    });

    test('listBatchStudents fetches and parses students for a batch', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {
              'student_id': 10,
              'registration_no': '2021331010',
              'official_name': 'Rafiq Ahmed',
              'id_photo_url': '/api/v1/media/students/10/id-photo',
              'verification_status': 'pending',
            },
          ]),
          200,
        );
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final students = await service.listBatchStudents(3);

      expect(captured.method, 'GET');
      expect(captured.url.toString(), '${ApiConfig.batchesBaseUrl}/3/students');
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(students, hasLength(1));
      expect(students.first.studentId, 10);
      expect(students.first.registrationNo, '2021331010');
      expect(students.first.officialName, 'Rafiq Ahmed');
      expect(
        students.first.idPhotoUrl,
        '/api/v1/media/students/10/id-photo',
      );
      expect(students.first.verificationStatus, 'pending');
    });

    test('addManualStudent JSON path sends payload and parses student', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'student_id': 25,
            'registration_no': '2021331025',
            'official_name': 'Sumaiya Akter',
            'id_photo_url': null,
            'verification_status': 'pending',
          }),
          201,
        );
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final student = await service.addManualStudent(
        batchId: 5,
        officialName: ' Sumaiya Akter ',
        registrationNo: ' 2021331025 ',
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), '${ApiConfig.batchesBaseUrl}/5/students');
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(captured.headers['Content-Type'], contains('application/json'));
      expect(jsonDecode(captured.body), {
        'official_name': 'Sumaiya Akter',
        'registration_no': '2021331025',
      });
      expect(student.studentId, 25);
      expect(student.registrationNo, '2021331025');
      expect(student.officialName, 'Sumaiya Akter');
      expect(student.idPhotoUrl, isNull);
      expect(student.verificationStatus, 'pending');
    });

    test('addManualStudent maps 409 conflict detail to ApiException', () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Registration number already exists.'}),
          409,
        );
      });
      final service = BatchImportService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      await expectLater(
        service.addManualStudent(
          batchId: 5,
          officialName: 'Sumaiya Akter',
          registrationNo: '2021331025',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having(
                (e) => e.message,
                'message',
                'Registration number already exists.',
              ),
        ),
      );
    });
  });
}
