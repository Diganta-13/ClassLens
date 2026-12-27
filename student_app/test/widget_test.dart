import 'package:flutter_test/flutter_test.dart';

import 'package:student_app/main.dart';

void main() {
  testWidgets('Student app renders login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ClassLensStudentApp(skipSessionCheck: true));
    await tester.pumpAndSettle();

    expect(find.text('ClassLens Student'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}
