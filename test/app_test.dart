import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viajeencomun/app.dart';

void main() {
  testWidgets('switches the app language between Spanish and English', (
    tester,
  ) async {
    await dotenv.load();
    await tester.pumpWidget(
      const ViajeEnComunApp(initializationError: 'test initialization error'),
    );

    expect(find.text('No se pudo inicializar Supabase'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text('Could not initialize Supabase'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text('No se pudo inicializar Supabase'), findsOneWidget);
  });
}
