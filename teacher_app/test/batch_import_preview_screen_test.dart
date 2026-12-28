import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacher_app/models/batch_import_models.dart';
import 'package:teacher_app/screens/batch_import_preview_screen.dart';
import 'package:teacher_app/services/api_service.dart';
import 'package:teacher_app/services/batch_import_service.dart';

class _FakeApiService extends ApiService {
  @override
  Future<String?> getToken() async => 'fake-token';
}

class _FakeBatchImportService extends BatchImportService {
  _FakeBatchImportService({required super.apiService});

  @override
  Future<Map<String, String>> authHeaders({bool jsonContent = false}) async {
    return {
      'Authorization': 'Bearer fake-token',
      if (jsonContent) 'Content-Type': 'application/json',
    };
  }
}

void main() {
  Widget buildSubject(List<ImportCandidate> candidates) {
    final apiService = _FakeApiService();
    final batchImportService = _FakeBatchImportService(apiService: apiService);
    return MaterialApp(
      home: BatchImportPreviewScreen(
        initialCandidates: candidates,
        batchImportService: batchImportService,
        apiService: apiService,
      ),
    );
  }

  testWidgets('displays summary counts and duplicate resolution when duplicates exist',
      (WidgetTester tester) async {
    const candidates = [
      ImportCandidate(
        registrationNo: '2021331001',
        officialName: 'Alice Rahman',
        department: 'CSE',
        batchName: '2021',
        confidence: 0.95,
      ),
      ImportCandidate(
        registrationNo: '2021331002',
        officialName: 'Bob Karim',
        department: 'CSE',
        batchName: '2021',
        confidence: 0.72,
        warnings: ['Low contrast'],
        isDuplicate: true,
        duplicateSource: 'database',
      ),
    ];

    await tester.pumpWidget(buildSubject(candidates));
    await tester.pumpAndSettle();

    expect(find.text('Total: 2'), findsOneWidget);
    expect(find.text('Needs Review: 1'), findsOneWidget);
    expect(find.text('Duplicates: 1'), findsOneWidget);
    expect(find.text('Duplicate (DB)'), findsOneWidget);
    expect(find.text('Skip duplicates'), findsOneWidget);
    expect(find.text('Update existing'), findsOneWidget);
    expect(find.text('Confirm & Save Import (2)'), findsOneWidget);
  });

  testWidgets('hides duplicate resolution control when no duplicates exist',
      (WidgetTester tester) async {
    const candidates = [
      ImportCandidate(
        registrationNo: '2021331001',
        officialName: 'Alice Rahman',
        department: 'CSE',
        batchName: '2021',
        confidence: 0.94,
      ),
    ];

    await tester.pumpWidget(buildSubject(candidates));
    await tester.pumpAndSettle();

    expect(find.text('Total: 1'), findsOneWidget);
    expect(find.text('Needs Review: 0'), findsOneWidget);
    expect(find.text('Duplicates: 0'), findsOneWidget);
    expect(find.text('Skip duplicates'), findsNothing);
    expect(find.text('Update existing'), findsNothing);
  });

  testWidgets('edits candidate official name via dialog',
      (WidgetTester tester) async {
    const candidates = [
      ImportCandidate(
        registrationNo: '2021331003',
        officialName: 'Nadia Islam',
        department: 'CSE',
        batchName: '2021',
        confidence: 0.91,
      ),
    ];

    await tester.pumpWidget(buildSubject(candidates));
    await tester.pumpAndSettle();

    expect(find.text('Nadia Islam'), findsOneWidget);

    await tester.ensureVisible(find.text('Edit'));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final nameField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(TextFormField, 'Official Name'),
    );
    await tester.enterText(nameField, 'Nadia Sultana');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Nadia Islam'), findsNothing);
    expect(find.text('Nadia Sultana'), findsOneWidget);
  });
}
