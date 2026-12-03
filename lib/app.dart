import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_language.dart';
import 'features/auth/auth_gate.dart';
import 'supabase_config.dart';

class ViajeEnComunApp extends StatefulWidget {
  const ViajeEnComunApp({
    super.key,
    this.initializationError,
    this.initialPasswordRecovery = false,
  });

  final String? initializationError;
  final bool initialPasswordRecovery;

  @override
  State<ViajeEnComunApp> createState() => _ViajeEnComunAppState();
}

class _ViajeEnComunAppState extends State<ViajeEnComunApp> {
  Locale _locale = const Locale('es', 'ES');

  @override
  Widget build(BuildContext context) {
    final missingConfiguration =
        supabaseUrl.isEmpty || supabasePublishableKey.isEmpty;
    return AppLocaleScope(
      locale: _locale,
      onLocaleChanged: (locale) => setState(() => _locale = locale),
      child: MaterialApp(
        title: 'Viaje en Común',
        debugShowCheckedModeBanner: false,
        locale: _locale,
        supportedLocales: const [Locale('es', 'ES'), Locale('en', 'GB')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff176b5b)),
          useMaterial3: true,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
        ),
        home: widget.initializationError == null && !missingConfiguration
            ? AuthGate(initialPasswordRecovery: widget.initialPasswordRecovery)
            : _ConfigurationPage(
                error: widget.initializationError,
                missingConfiguration: missingConfiguration,
              ),
      ),
    );
  }
}

class _ConfigurationPage extends StatelessWidget {
  const _ConfigurationPage({
    required this.error,
    required this.missingConfiguration,
  });

  final String? error;
  final bool missingConfiguration;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Viaje en Común'),
        actions: const [LanguageToggle()],
      ),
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
                      ? context.tr(
                          'Falta configurar Supabase',
                          'Supabase is not configured in the .env file',
                        )
                      : context.tr(
                          'No se pudo inicializar Supabase',
                          'Could not initialize Supabase',
                        ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  error == null
                      ? context.tr(
                          'Configura SUPABASE_URL y '
                              'SUPABASE_PUBLISHABLE_KEY en .env.',
                          'Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY '
                              'in .env.',
                        )
                      : error!,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
