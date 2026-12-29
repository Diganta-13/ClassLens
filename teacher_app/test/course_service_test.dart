import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:teacher_app/config/api_config.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/course_service.dart';

class _FakeApiService extends ApiService {
  String? token;

  _FakeApiService({this.token});

  @override
  Future<String?> getToken() async => token;
}

void main() {
  group('ApiConfig Phase 3 URL helper', () {
    test('exposes coursesBaseUrl derived from baseUrl', () {
      expect(ApiConfig.coursesBaseUrl, '${ApiConfig.baseUrl}/api/v1/courses');
    });
  });

  group('CourseService', () {
    test('throws 401 ApiException when token is missing', () async {
      var requestCalled = false;
      final client = MockClient((_) async {
        requestCalled = true;
        return http.Response('[]', 200);
      });
      final service = CourseService(
        apiService: _FakeApiService(token: null),
        client: client,
      );

      await expectLater(
        service.listCourses(),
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

    test('createCourse sends contract JSON and parses result', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'course_id': 11,
            'course_code': 'CSE-350',
            'course_name': 'Software Engineering Design Project',
            'batch_id': 3,
            'course_start_date': '2026-01-15',
            'enrolled_count': 42,
          }),
          201,
        );
      });
      final service = CourseService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final result = await service.createCourse(
        courseCode: ' CSE-350 ',
        courseName: ' Software Engineering Design Project ',
        batchId: 3,
        courseStartDate: ' 2026-01-15 ',
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), ApiConfig.coursesBaseUrl);
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(captured.headers['Content-Type'], contains('application/json'));
      expect(jsonDecode(captured.body), {
        'course_code': 'CSE-350',
        'course_name': 'Software Engineering Design Project',
        'batch_id': 3,
        'course_start_date': '2026-01-15',
      });

      expect(result.courseId, 11);
      expect(result.courseCode, 'CSE-350');
      expect(result.courseName, 'Software Engineering Design Project');
      expect(result.batchId, 3);
      expect(result.courseStartDate, '2026-01-15');
      expect(result.enrolledCount, 42);

      final summary = result.toCourseSummary();
      expect(summary.courseId, 11);
      expect(summary.courseCode, 'CSE-350');
      expect(summary.courseName, 'Software Engineering Design Project');
      expect(summary.batchId, 3);
      expect(summary.courseStartDate, '2026-01-15');
    });

    test('listCourses fetches and parses course summaries', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {
              'course_id': 1,
              'course_code': 'CSE-350',
              'course_name': 'SEDP',
              'batch_id': 2,
              'course_start_date': '2026-01-15',
            },
            {
              'course_id': 2,
              'course_code': 'CSE-321',
              'course_name': 'Operating Systems',
              'batch_id': 2,
              'course_start_date': '2026-01-20',
            },
          ]),
          200,
        );
      });
      final service = CourseService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final courses = await service.listCourses();

      expect(captured.method, 'GET');
      expect(captured.url.toString(), ApiConfig.coursesBaseUrl);
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(courses, hasLength(2));
      expect(courses.first.courseId, 1);
      expect(courses.first.courseCode, 'CSE-350');
      expect(courses.first.courseName, 'SEDP');
      expect(courses.first.batchId, 2);
      expect(courses.first.courseStartDate, '2026-01-15');
    });

    test('getCourseRoster fetches and parses roster students', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([
            {
              'student_id': 101,
              'registration_no': '2021331001',
              'official_name': 'Alice Rahman',
              'effective_from': '2026-01-15',
              'status': 'active',
            },
          ]),
          200,
        );
      });
      final service = CourseService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: client,
      );

      final roster = await service.getCourseRoster(11);

      expect(captured.method, 'GET');
      expect(captured.url.toString(), '${ApiConfig.coursesBaseUrl}/11/roster');
      expect(captured.headers['Authorization'], 'Bearer jwt-token');
      expect(roster, hasLength(1));
      expect(roster.first.studentId, 101);
      expect(roster.first.registrationNo, '2021331001');
      expect(roster.first.officialName, 'Alice Rahman');
      expect(roster.first.effectiveFrom, '2026-01-15');
      expect(roster.first.status, 'active');
    });

    test('maps 403 and 404 backend detail to ApiException', () async {
      final forbiddenClient = MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Not authorized to view this course roster.'}),
          403,
        );
      });
      final forbiddenService = CourseService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: forbiddenClient,
      );

      await expectLater(
        forbiddenService.getCourseRoster(99),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having(
                (e) => e.message,
                'message',
                'Not authorized to view this course roster.',
              ),
        ),
      );

      final notFoundClient = MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Batch not found.'}),
          404,
        );
      });
      final notFoundService = CourseService(
        apiService: _FakeApiService(token: 'jwt-token'),
        client: notFoundClient,
      );

      await expectLater(
        notFoundService.createCourse(
          courseCode: 'CSE-999',
          courseName: 'Unknown Batch Course',
          batchId: 999,
          courseStartDate: '2026-01-15',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'Batch not found.'),
        ),
      );
    });
  });
}
