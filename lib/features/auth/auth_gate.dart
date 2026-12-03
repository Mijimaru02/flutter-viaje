import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../trips/trips_page.dart';
import 'auth_page.dart';
import 'password_recovery_page.dart';

bool isPasswordRecoveryRedirect(Uri uri) =>
    uri.queryParameters['type'] == 'recovery' ||
    Uri.splitQueryString(uri.fragment)['type'] == 'recovery';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, this.initialPasswordRecovery = false});

  final bool initialPasswordRecovery;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _passwordRecovery = false;
  late bool _initialRecoveryPending = widget.initialPasswordRecovery;

  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      initialData: AuthState(
        AuthChangeEvent.initialSession,
        client.auth.currentSession,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final hasSession = client.auth.currentSession != null;
        if (snapshot.data?.event == AuthChangeEvent.passwordRecovery &&
            hasSession) {
          _passwordRecovery = true;
          _initialRecoveryPending = false;
        } else if (snapshot.data?.event == AuthChangeEvent.initialSession &&
            !hasSession) {
          _initialRecoveryPending = false;
        } else if (snapshot.data?.event == AuthChangeEvent.signedOut) {
          _passwordRecovery = false;
          _initialRecoveryPending = false;
        }
        if (hasSession && (_passwordRecovery || _initialRecoveryPending)) {
          return PasswordRecoveryPage(
            onCompleted: () => setState(() {
              _passwordRecovery = false;
              _initialRecoveryPending = false;
            }),
          );
        }
        if (!hasSession) {
          return const AuthPage();
        }
        return TripsPage(
          initialInvitationToken: Uri.base.queryParameters['invite'],
        );
      },
    );
  }
}
