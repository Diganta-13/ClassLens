import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:student_app/screens/registration_lookup_screen.dart';
import 'package:student_app/services/identity_service.dart';

void main() {
  Future<void> lookup(WidgetTester tester, String regNo) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Registration No.'),
      regNo,
    );
    final button = find.widgetWithText(FilledButton, 'Look Up Record');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'eligible student with ID photo shows record and Continue to Live Camera Check button',
      (WidgetTester tester) async {
    final service = IdentityService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'student_id': 1,
            'registration_no': '2022331001',
            'official_name': 'Alice Rahman',
            'has_id_photo': true,
            'verification_status': 'pending',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationLookupScreen(identityService: service),
      ),
    );
    await lookup(tester, '2022331001');

    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('2022331001'), findsWidgets);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Continue to Live Camera Check'), findsOneWidget);
  });

  testWidgets(
      'student without ID photo shows manual Teacher Review bypass message and hides camera button',
      (WidgetTester tester) async {
    final service = IdentityService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'student_id': 2,
            'registration_no': '2022331002',
            'official_name': 'Bob Karim',
            'has_id_photo': false,
            'verification_status': 'pending',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationLookupScreen(identityService: service),
      ),
    );
    await lookup(tester, '2022331002');

    expect(find.text('Bob Karim'), findsOneWidget);
    expect(
      find.text(
        'No ID-card photo on file. ID-photo comparison is bypassed—please request manual Teacher Review before your account can be marked verified.',
      ),
      findsOneWidget,
    );
    expect(find.text('Continue to Live Camera Check'), findsNothing);
  });

  testWidgets(
      'already-verified student shows verified message and hides camera button',
      (WidgetTester tester) async {
    final service = IdentityService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'student_id': 3,
            'registration_no': '2022331003',
            'official_name': 'Nadia Islam',
            'has_id_photo': true,
            'verification_status': 'verified',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationLookupScreen(identityService: service),
      ),
    );
    await lookup(tester, '2022331003');

    expect(find.text('Nadia Islam'), findsOneWidget);
    expect(find.text('Verified'), findsOneWidget);
    expect(
      find.text(
        'Your identity is already verified. You can sign in and proceed to Face Enrollment.',
      ),
      findsOneWidget,
    );
    expect(find.text('Continue to Live Camera Check'), findsNothing);
  });

  testWidgets('404 lookup displays inline error banner with backend detail',
      (WidgetTester tester) async {
    final service = IdentityService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({'detail': 'Student record not found.'}),
          404,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationLookupScreen(identityService: service),
      ),
    );
    await lookup(tester, '9999999999');

    expect(find.text('Student record not found.'), findsOneWidget);
    expect(find.text('Continue to Live Camera Check'), findsNothing);
  });
}
