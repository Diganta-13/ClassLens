import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacher_app/screens/courses_screen.dart';
import 'package:teacher_app/screens/create_course_screen.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/batch_import_service.dart';
import 'package:teacher_app/services/course_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-token';
}

void main() {
  group('CoursesScreen', () {
    testWidgets('renders fetched courses with resolved batch label',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/courses')) {
          return http.Response(
            jsonEncode([
              {
                'course_id': 1,
                'course_code': 'CSE-350',
                'course_name': 'Software Engineering Design Project',
                'batch_id': 2,
                'course_start_date': '2026-01-15',
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/api/v1/batches')) {
          return http.Response(
            jsonEncode([
              {
                'batch_id': 2,
                'department': 'CSE',
                'batch_name': '2022-23',
                'student_count': 42,
              },
            ]),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: CoursesScreen(
            courseService: CourseService(
              apiService: apiService,
              client: client,
            ),
            batchImportService: BatchImportService(
              apiService: apiService,
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CSE-350'), findsOneWidget);
      expect(find.text('Software Engineering Design Project'), findsOneWidget);
      expect(find.text('CSE — 2022-23'), findsOneWidget);
      expect(find.text('Starts 2026-01-15'), findsOneWidget);
    });

    testWidgets('handles empty course list state', (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((_) async => http.Response('[]', 200));

      await tester.pumpWidget(
        MaterialApp(
          home: CoursesScreen(
            courseService: CourseService(
              apiService: apiService,
              client: client,
            ),
            batchImportService: BatchImportService(
              apiService: apiService,
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No courses yet'), findsOneWidget);
      expect(find.text('Create Course'), findsOneWidget);
    });
  });

  group('CreateCourseScreen', () {
    testWidgets(
        'displays loaded batches, Full Batch Enrollment note, and validates required fields',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/batches')) {
          return http.Response(
            jsonEncode([
              {
                'batch_id': 5,
                'department': 'CSE',
                'batch_name': '2022-23',
                'student_count': 42,
              },
            ]),
            200,
          );
        }
        return http.Response('{}', 201);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: CreateCourseScreen(
            courseService: CourseService(
              apiService: apiService,
              client: client,
            ),
            batchImportService: BatchImportService(
              apiService: apiService,
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Full Batch Enrollment: all students in the selected batch will be automatically added to this course's roster upon creation.",
        ),
        findsOneWidget,
      );

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      expect(find.text('CSE — 2022-23 (42 students)'), findsWidgets);
      await tester.tap(find.text('CSE — 2022-23 (42 students)').last);
      await tester.pumpAndSettle();

      final submitButton = find.widgetWithText(FilledButton, 'Create Course');
      await tester.ensureVisible(submitButton);
      await tester.pumpAndSettle();
      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      expect(find.text('Enter course code'), findsOneWidget);
      expect(find.text('Enter course name'), findsOneWidget);
    });
  });
}
