import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'features/auth/auth_gate.dart';
import 'supabase_config.dart';

class ViajeEnComunApp extends StatelessWidget {
  const ViajeEnComunApp({super.key, this.initializationError});

  final String? initializationError;

  @override
  Widget build(BuildContext context) {
    final missingConfiguration =
        supabaseUrl.isEmpty || supabasePublishableKey.isEmpty;
    return MaterialApp(
      title: 'Viaje en Común',
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff176b5b)),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: initializationError == null && !missingConfiguration
          ? const AuthGate()
          : _ConfigurationPage(
              error:
                  initializationError ??
                  'Inicia la app con SUPABASE_URL y '
                      'SUPABASE_PUBLISHABLE_KEY.',
              missingConfiguration: missingConfiguration,
            ),
    );
  }
}

class _ConfigurationPage extends StatelessWidget {
  const _ConfigurationPage({
    required this.error,
    required this.missingConfiguration,
  });

  final String error;
  final bool missingConfiguration;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Viaje en Común')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 48),
                const SizedBox(height: 16),
                Text(
                  missingConfiguration
                      ? 'Falta configurar Supabase'
                      : 'No se pudo inicializar Supabase',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(error, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
