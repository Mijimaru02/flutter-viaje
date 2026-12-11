import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viajeencomun/app_language.dart';
import 'package:viajeencomun/features/auth/auth_page.dart';

void main() {
  testWidgets('forgot-password navigation uses a separate email field', (
    tester,
  ) async {
    await tester.pumpWidget(
      AppLocaleScope(
        locale: const Locale('es', 'ES'),
        onLocaleChanged: (_) {},
        child: const MaterialApp(home: AuthPage()),
      ),
    );

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'principal@example.com',
    );
    await tester.tap(find.text('He olvidado mi contraseña'));
    await tester.pumpAndSettle();

    expect(find.text('Recuperar contraseña'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).controller?.text,
      isEmpty,
    );
  });
}
