import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viajeencomun/app_feedback.dart';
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

  testWidgets('shows errors in a banner at the top of the scaffold', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Header')),
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showErrorBanner(context, 'An error occurred'),
              child: const Text('Show error'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Show error'));
    await tester.pumpAndSettle();

    final error = find.text('An error occurred');
    expect(find.byType(MaterialBanner), findsOneWidget);
    expect(
      tester.getTopLeft(error).dy,
      lessThan(tester.getCenter(find.byType(Scaffold)).dy),
    );
  });
}
