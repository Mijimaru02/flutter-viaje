import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_language.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _loginError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _loginError = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {'display_name': _name.text.trim()},
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Cuenta creada. Confirma el correo si se solicita.',
                'Account created. Confirm your email if requested.',
              ),
            ),
          ),
        );
      } else {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (error) {
      if (!_register && error.code == 'invalid_credentials') {
        if (mounted) {
          setState(
            () => _loginError = context.tr(
              'El correo o la contraseña no son correctos.',
              'The email or password is incorrect.',
            ),
          );
        }
      } else {
        _showError(error.message);
      }
    } catch (error) {
      if (mounted) {
        _showError(
          '${context.tr('No se pudo completar el acceso:', 'Could not complete sign in:')} $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoverPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError(
        context.tr(
          'Introduce un correo válido para recuperar el acceso.',
          'Enter a valid email address to recover your account.',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email,
        redirectTo: kIsWeb
            ? '${Uri.base.origin}/?type=recovery'
            : 'com.example.viajeencomun://reset-callback',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Se ha enviado el correo de recuperación.',
              'Password recovery email sent.',
            ),
          ),
        ),
      );
    } on AuthException catch (error) {
      _showError(error.message);
    } catch (error) {
      _showError(
        '${context.tr('No se pudo solicitar la recuperación:', 'Could not request password recovery:')} $error',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(actions: const [LanguageToggle()]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.travel_explore, size: 52),
                    const SizedBox(height: 12),
                    Text(
                      _register
                          ? context.tr('Crear cuenta', 'Create account')
                          : 'Viaje en Común',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 24),
                    if (_register) ...[
                      TextFormField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Nombre visible',
                            'Display name',
                          ),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? context.tr(
                                'Introduce tu nombre',
                                'Enter your name',
                              )
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        if (_loginError != null) {
                          setState(() => _loginError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: context.tr('Correo', 'Email'),
                        error: _loginError == null
                            ? null
                            : const SizedBox.shrink(),
                      ),
                      validator: (value) =>
                          value == null ||
                              !RegExp(r'^[^@]+@[^@]+\.[^@]+$')
                                  .hasMatch(value.trim())
                          ? context.tr(
                              'Introduce un correo válido',
                              'Enter a valid email address',
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: true,
                      onChanged: (_) {
                        if (_loginError != null) {
                          setState(() => _loginError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: context.tr('Contraseña', 'Password'),
                        errorText: _loginError,
                      ),
                      validator: (value) => value == null || value.length < 8
                          ? context.tr(
                              'Usa al menos 8 caracteres',
                              'Use at least 8 characters',
                            )
                          : null,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _register
                                  ? context.tr('Crear cuenta', 'Create account')
                                  : context.tr('Iniciar sesión', 'Sign in'),
                            ),
                    ),
                    if (!_register)
                      TextButton(
                        onPressed: _busy ? null : _recoverPassword,
                        child: Text(
                          context.tr(
                            'He olvidado mi contraseña',
                            'I forgot my password',
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _register = !_register;
                              _loginError = null;
                            }),
                      child: Text(
                        _register
                            ? context.tr(
                                'Ya tengo una cuenta',
                                'I already have an account',
                              )
                            : context.tr(
                                'Crear una cuenta nueva',
                                'Create a new account',
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
