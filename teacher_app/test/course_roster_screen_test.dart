import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacher_app/models/course_models.dart';
import 'package:teacher_app/screens/course_roster_screen.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/course_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-token';
}

void main() {
  const sampleCourse = CourseSummary(
    courseId: 11,
    courseCode: 'CSE-350',
    courseName: 'Software Engineering Design Project',
    batchId: 2,
    courseStartDate: '2026-01-15',
  );

  group('CourseRosterScreen', () {
    testWidgets(
        'renders course summary card, enrolled count badge, and roster rows',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/courses/11/roster')) {
          return http.Response(
            jsonEncode([
              {
                'student_id': 101,
                'registration_no': '2021331001',
                'official_name': 'Alice Rahman',
                'effective_from': '2026-01-15',
                'status': 'active',
              },
              {
                'student_id': 102,
                'registration_no': '2021331002',
                'official_name': 'Bob Karim',
                'effective_from': '2026-01-16',
                'status': 'pending_review',
              },
            ]),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: CourseRosterScreen(
            course: sampleCourse,
            batchLabel: 'CSE — 2022-23',
            courseService: CourseService(
              apiService: apiService,
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CSE-350 Roster'), findsOneWidget);
      expect(find.text('CSE-350'), findsOneWidget);
      expect(find.text('Software Engineering Design Project'), findsOneWidget);
      expect(find.text('CSE — 2022-23'), findsOneWidget);
      expect(find.text('Starts 2026-01-15'), findsOneWidget);
      expect(find.text('2 Enrolled'), findsOneWidget);

      expect(find.text('Alice Rahman'), findsOneWidget);
      expect(find.text('2021331001'), findsOneWidget);
      expect(find.text('Effective from 2026-01-15'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);

      expect(find.text('Bob Karim'), findsOneWidget);
      expect(find.text('2021331002'), findsOneWidget);
      expect(find.text('Effective from 2026-01-16'), findsOneWidget);
      expect(find.text('Pending Review'), findsOneWidget);
    });

    testWidgets('handles empty roster state cleanly',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((_) async => http.Response('[]', 200));

      await tester.pumpWidget(
        MaterialApp(
          home: CourseRosterScreen(
            course: sampleCourse,
            batchLabel: 'CSE — 2022-23',
            courseService: CourseService(
              apiService: apiService,
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 Enrolled'), findsOneWidget);
      expect(find.text('No students enrolled yet'), findsOneWidget);
      expect(
        find.text('No students are enrolled in this course roster yet.'),
        findsOneWidget,
      );
    });
  });
}
