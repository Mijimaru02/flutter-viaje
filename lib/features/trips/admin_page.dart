import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_feedback.dart';
import '../../app_language.dart';
import 'trip_detail_page.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _client = Supabase.instance.client;
  bool _loading = true;
  Object? _error;
  List<Map<String, dynamic>> _trips = [];
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _client.functions.invoke(
        'admin-users',
        body: {'action': 'list'},
      );
      final result = Map<String, dynamic>.from(response.data as Map);
      final users = (result['users'] as List)
          .map((user) => Map<String, dynamic>.from(user as Map))
          .toList();
      final profiles = await _client.from('profiles').select('id,display_name');
      final profileNames = {
        for (final profile in profiles)
          profile['id'] as String: profile['display_name'] as String,
      };
      final trips = await _client
          .from('trips')
          .select(
            'id,title,destination,start_date,end_date,description,archived_at',
          )
          .order('start_date');
      for (final user in users) {
        user['display_name'] = profileNames[user['id']] ?? '';
      }
      users.sort(
        (a, b) => (a['email'] as String? ?? '').compareTo(
          b['email'] as String? ?? '',
        ),
      );
      if (mounted) {
        setState(() {
          _users = users;
          _trips = trips.map(Map<String, dynamic>.from).toList();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editProfile(Map<String, dynamic> user) async {
    final controller = TextEditingController(
      text: user['display_name'] as String,
    );
    final formKey = GlobalKey<FormState>();
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Editar perfil', 'Edit profile')),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: context.tr('Nombre visible', 'Display name'),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? context.tr('Campo obligatorio', 'Required field')
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Cancelar', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, controller.text.trim());
                }
              },
              child: Text(context.tr('Guardar', 'Save')),
            ),
          ],
        ),
      );
      if (!mounted || name == null) return;
      await _client
          .from('profiles')
          .update({'display_name': name})
          .eq('id', user['id']);
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo actualizar el perfil:', 'Could not update the profile:')} $error',
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editCredentials(Map<String, dynamic> user) async {
    final emailController = TextEditingController(
      text: user['email'] as String? ?? '',
    );
    final passwordController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    try {
      final changes = await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Cambiar credenciales', 'Change credentials')),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: context.tr('Correo', 'Email'),
                  ),
                  validator: (value) =>
                      value == null ||
                          !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(value.trim())
                      ? context.tr(
                          'Introduce un correo válido',
                          'Enter a valid email',
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Nueva contraseña (opcional)',
                      'New password (optional)',
                    ),
                    helperText: context.tr(
                      'Déjalo vacío para no cambiarla.',
                      'Leave blank to keep the current password.',
                    ),
                  ),
                  validator: (value) =>
                      value != null && value.isNotEmpty && value.length < 8
                      ? context.tr(
                          'Usa al menos 8 caracteres',
                          'Use at least 8 characters',
                        )
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Cancelar', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, {
                    'email': emailController.text.trim(),
                    'password': passwordController.text,
                  });
                }
              },
              child: Text(context.tr('Guardar', 'Save')),
            ),
          ],
        ),
      );
      if (!mounted || changes == null) return;
      final body = <String, String>{
        'action': 'update',
        'user_id': user['id'] as String,
      };
      if (changes['email'] != user['email']) {
        body['email'] = changes['email']!;
      }
      if (changes['password']!.isNotEmpty) {
        body['password'] = changes['password']!;
      }
      if (body.length == 2) return;
      await _client.functions.invoke('admin-users', body: body);
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudieron cambiar las credenciales:', 'Could not change the credentials:')} $error',
        );
      }
    } finally {
      emailController.dispose();
      passwordController.dispose();
    }
  }

  bool _isBanned(Map<String, dynamic> user) {
    final value = user['banned_until'] as String?;
    final until = value == null ? null : DateTime.tryParse(value);
    return until != null && until.isAfter(DateTime.now());
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('Cancelar', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _toggleBan(Map<String, dynamic> user) async {
    final banned = _isBanned(user);
    final confirmed = await _confirm(
      title: banned
          ? context.tr('Reactivar cuenta', 'Reactivate account')
          : context.tr('Desactivar cuenta', 'Disable account'),
      message: banned
          ? context.tr(
              'El usuario podrá volver a iniciar sesión.',
              'The user will be able to sign in again.',
            )
          : context.tr(
              'El usuario no podrá iniciar sesión hasta que se reactive.',
              'The user will not be able to sign in until reactivated.',
            ),
      confirmLabel: banned
          ? context.tr('Reactivar', 'Reactivate')
          : context.tr('Desactivar', 'Disable'),
    );
    if (!mounted || !confirmed) return;
    try {
      await _client.functions.invoke(
        'admin-users',
        body: {
          'action': 'set_banned',
          'user_id': user['id'],
          'banned': !banned,
        },
      );
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo cambiar el estado de la cuenta:', 'Could not change the account status:')} $error',
        );
      }
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> user) async {
    final confirmed = await _confirm(
      title: context.tr('Eliminar cuenta', 'Delete account'),
      message: context.tr(
        'Se eliminará la cuenta de ${user['email']}. Esta acción no se puede deshacer. Si conserva datos relacionados, Supabase rechazará el borrado; puedes desactivarla en su lugar.',
        'The account for ${user['email']} will be deleted. This cannot be undone. Supabase may reject deletion while related data exists; disable the account instead.',
      ),
      confirmLabel: context.tr('Eliminar', 'Delete'),
    );
    if (!mounted || !confirmed) return;
    try {
      await _client.functions.invoke(
        'admin-users',
        body: {'action': 'delete', 'user_id': user['id']},
      );
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo eliminar la cuenta:', 'Could not delete the account:')} $error',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('Administración', 'Administration')),
          bottom: TabBar(
            tabs: [
              Tab(text: context.tr('Viajes', 'Trips')),
              Tab(text: context.tr('Usuarios', 'Users')),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${context.tr('No se pudo cargar la administración:', 'Could not load administration:')} $_error',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: _load,
                        child: Text(context.tr('Reintentar', 'Retry')),
                      ),
                    ],
                  ),
                ),
              )
            : TabBarView(children: [_buildTrips(), _buildUsers()]),
      ),
    );
  }

  Widget _buildTrips() {
    if (_trips.isEmpty) {
      return Center(
        child: Text(context.tr('No hay viajes.', 'There are no trips.')),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        itemCount: _trips.length,
        itemBuilder: (context, index) {
          final trip = _trips[index];
          return ListTile(
            leading: const CircleAvatar(child: Icon(Icons.flight_takeoff)),
            title: Text(trip['title'] as String),
            subtitle: Text(
              '${trip['destination']} · ${trip['start_date']} – ${trip['end_date']}'
              '${trip['archived_at'] == null ? '' : ' · ${context.tr('Archivado', 'Archived')}'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      TripDetailPage(trip: {...trip, 'role': 'propietario'}),
                ),
              );
              if (mounted) await _load();
            },
          );
        },
      ),
    );
  }

  Widget _buildUsers() {
    if (_users.isEmpty) {
      return Center(
        child: Text(context.tr('No hay usuarios.', 'There are no users.')),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        itemCount: _users.length,
        itemBuilder: (context, index) {
          final user = _users[index];
          final isBanned = _isBanned(user);
          final isCurrentUser = user['id'] == _client.auth.currentUser?.id;
          return ListTile(
            leading: CircleAvatar(
              child: Icon(
                isBanned ? Icons.person_off_outlined : Icons.person_outline,
              ),
            ),
            title: Text(user['display_name'] as String),
            subtitle: Text(
              '${user['email'] ?? ''}${isBanned ? ' · ${context.tr('Desactivado', 'Disabled')}' : ''}',
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (action) {
                switch (action) {
                  case 'profile':
                    _editProfile(user);
                  case 'credentials':
                    _editCredentials(user);
                  case 'ban':
                    _toggleBan(user);
                  case 'delete':
                    _deleteUser(user);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'profile',
                  child: Text(context.tr('Editar perfil', 'Edit profile')),
                ),
                PopupMenuItem(
                  value: 'credentials',
                  child: Text(
                    context.tr('Cambiar credenciales', 'Change credentials'),
                  ),
                ),
                PopupMenuItem(
                  value: 'ban',
                  enabled: !isCurrentUser,
                  child: Text(
                    isBanned
                        ? context.tr('Reactivar cuenta', 'Reactivate account')
                        : context.tr('Desactivar cuenta', 'Disable account'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  enabled: !isCurrentUser,
                  child: Text(context.tr('Eliminar cuenta', 'Delete account')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
