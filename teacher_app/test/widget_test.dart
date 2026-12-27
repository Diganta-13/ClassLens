import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_app/main.dart';

void main() {
  testWidgets('Teacher app renders login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ClassLensTeacherApp(skipSessionCheck: true));
    await tester.pumpAndSettle();

    expect(find.text('ClassLens Teacher'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}
