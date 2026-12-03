import 'package:flutter_dotenv/flutter_dotenv.dart';

String get supabaseUrl => dotenv.env['SUPABASE_URL'] ?? '';
String get supabasePublishableKey =>
    dotenv.env['SUPABASE_PUBLISHABLE_KEY'] ?? '';
