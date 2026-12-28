import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacher_app/models/batch_import_models.dart';
import 'package:teacher_app/screens/add_manual_student_screen.dart';
import 'package:teacher_app/screens/batches_screen.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/batch_import_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-token';
}

void main() {
  group('BatchesScreen', () {
    testWidgets('displays fetched batches and student count badges',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode([
            {
              'batch_id': 1,
              'department': 'CSE',
              'batch_name': '2021',
              'student_count': 42,
            },
            {
              'batch_id': 2,
              'department': 'EEE',
              'batch_name': '2022',
              'student_count': 1,
            },
          ]),
          200,
        );
      });
      final batchImportService = BatchImportService(
        apiService: apiService,
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BatchesScreen(
            batchImportService: batchImportService,
            apiService: apiService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CSE'), findsOneWidget);
      expect(find.text('2021'), findsOneWidget);
      expect(find.text('42 students'), findsOneWidget);
      expect(find.text('EEE'), findsOneWidget);
      expect(find.text('2022'), findsOneWidget);
      expect(find.text('1 student'), findsOneWidget);
    });

    testWidgets('displays empty state when no batches exist',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((_) async => http.Response('[]', 200));
      final batchImportService = BatchImportService(
        apiService: apiService,
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: BatchesScreen(
            batchImportService: batchImportService,
            apiService: apiService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No shared batches yet'), findsOneWidget);
      expect(
        find.textContaining('without re-uploading a PDF'),
        findsOneWidget,
      );
    });
  });

  group('AddManualStudentScreen', () {
    testWidgets(
        'shows optional-photo Teacher Review note and validates required fields',
        (WidgetTester tester) async {
      final apiService = _FakeApiService();
      final client = MockClient((_) async => http.Response('{}', 201));
      final batchImportService = BatchImportService(
        apiService: apiService,
        client: client,
      );
      const batch = BatchSummary(
        batchId: 1,
        department: 'CSE',
        batchName: '2021',
        studentCount: 42,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AddManualStudentScreen(
            batch: batch,
            batchImportService: batchImportService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'ID-card photo is optional. Students added without a photo will remain pending manual Teacher Review before being treated as verified.',
        ),
        findsOneWidget,
      );
      expect(find.text('Choose Image (Optional)'), findsOneWidget);

      await tester.ensureVisible(find.text('Save Student'));
      await tester.tap(find.text('Save Student'));
      await tester.pumpAndSettle();

      expect(find.text('Enter official name'), findsOneWidget);
      expect(find.text('Enter registration number'), findsOneWidget);
    });
  });
}
