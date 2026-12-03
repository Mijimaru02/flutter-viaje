import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_language.dart';

class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({super.key, required this.onCompleted});

  final VoidCallback onCompleted;

  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _updated = false;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: _password.text),
      );
      if (mounted) setState(() => _updated = true);
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('No se pudo actualizar la contraseña:', 'Could not update password:')} ${error.message}',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('No se pudo actualizar la contraseña:', 'Could not update password:')} $error',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('Nueva contraseña', 'New password')),
      actions: const [LanguageToggle()],
    ),
    body: _updated
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('Contraseña actualizada.', 'Password updated.'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: widget.onCompleted,
                    child: Text(context.tr('Continuar', 'Continue')),
                  ),
                ],
              ),
            ),
          )
        : Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Nueva contraseña',
                            'New password',
                          ),
                        ),
                        validator: (value) => value == null || value.length < 8
                            ? context.tr(
                                'Usa al menos 8 caracteres',
                                'Use at least 8 characters',
                              )
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirmation,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Repite la contraseña',
                            'Repeat password',
                          ),
                        ),
                        validator: (value) => value != _password.text
                            ? context.tr(
                                'Las contraseñas no coinciden',
                                'Passwords do not match',
                              )
                            : null,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                context.tr(
                                  'Actualizar contraseña',
                                  'Update password',
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
  );
}
