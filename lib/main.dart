import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'features/auth/auth_gate.dart';
import 'supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load();
  final initialPasswordRecovery = isPasswordRecoveryRedirect(Uri.base);
  await Future.wait([
    initializeDateFormatting('es'),
    initializeDateFormatting('en'),
  ]);
  String? initializationError;

  if (supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabasePublishableKey,
      );
    } catch (error) {
      initializationError = '$error';
    }
  }

  runApp(
    ViajeEnComunApp(
      initializationError: initializationError,
      initialPasswordRecovery: initialPasswordRecovery,
    ),
  );
}
