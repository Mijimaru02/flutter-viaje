import 'package:flutter_test/flutter_test.dart';
import 'package:viajeencomun/features/auth/auth_gate.dart';

void main() {
  test('the recovery redirect is identified by its recovery type', () {
    expect(
      isPasswordRecoveryRedirect(
        Uri.parse('https://example.com/?type=recovery'),
      ),
      isTrue,
    );
    expect(
      isPasswordRecoveryRedirect(
        Uri.parse('https://example.com/#access_token=token&type=recovery'),
      ),
      isTrue,
    );
    expect(
      isPasswordRecoveryRedirect(Uri.parse('https://example.com/')),
      isFalse,
    );
  });
}
