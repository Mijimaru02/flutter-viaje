import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_language.dart';
import '../../app_feedback.dart';
import 'trip_detail_page.dart';
import 'admin_page.dart';

class TripsPage extends StatefulWidget {
  const TripsPage({super.key, this.initialInvitationToken});

  final String? initialInvitationToken;

  @override
  State<TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<TripsPage> {
  bool _showArchived = false;
  bool _loading = true;
  Object? _error;
  List<Map<String, dynamic>> _trips = [];

  SupabaseClient get _client => Supabase.instance.client;
  bool get _isSuperuser =>
      _client.auth.currentUser?.appMetadata['role'] == 'superuser';

  String _roleLabel(String role) {
    switch (role) {
      case 'propietario':
        return context.tr('Propietario', 'Owner');
      case 'editor':
        return 'Editor';
      case 'lector':
        return context.tr('Lector', 'Viewer');
      default:
        return role;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadTrips();
    final token = widget.initialInvitationToken;
    if (token != null && token.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _acceptToken(token);
      });
    }
  }

  Future<void> _loadTrips() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('trip_members')
          .select(
            'role, trips(id,title,destination,start_date,end_date,description,archived_at)',
          )
          .eq('user_id', _client.auth.currentUser!.id);
      final trips =
          rows
              .map(
                (row) => {
                  ...Map<String, dynamic>.from(row['trips'] as Map),
                  'role': row['role'],
                },
              )
              .toList()
            ..sort(
              (a, b) => (a['start_date'] as String).compareTo(
                b['start_date'] as String,
              ),
            );
      if (mounted) setState(() => _trips = trips);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createTrip() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => const _CreateTripDialog(),
    );
    if (created == true) await _loadTrips();
  }

  Future<void> _acceptInvitation() async {
    final tokenController = TextEditingController();
    final token = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Aceptar invitación', 'Accept invitation')),
        content: TextField(
          controller: tokenController,
          decoration: InputDecoration(
            labelText: context.tr('Código de invitación', 'Invitation code'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Cancelar', 'Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, tokenController.text.trim()),
            child: Text(context.tr('Aceptar', 'Accept')),
          ),
        ],
      ),
    );
    tokenController.dispose();
    if (token == null || token.isEmpty) return;
    await _acceptToken(token);
  }

  Future<void> _acceptToken(String token) async {
    try {
      final result = await _client.rpc(
        'accept_trip_invitation',
        params: {'p_token': token},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result == 'already_member'
                ? context.tr(
                    'Ya formas parte de este viaje.',
                    'You are already part of this trip.',
                  )
                : context.tr('Te has unido al viaje.', 'You joined the trip.'),
          ),
        ),
      );
      await _loadTrips();
    } catch (error) {
      if (!mounted) return;
      showErrorBanner(
        context,
        '${context.tr('No se pudo aceptar la invitación:', 'Could not accept invitation:')} $error',
      );
    }
  }

  Future<void> _editProfile() async {
    final userId = _client.auth.currentUser!.id;
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    try {
      final profile = await _client
          .from('profiles')
          .select('display_name')
          .eq('id', userId)
          .single();
      if (!mounted) return;
      controller.text = profile['display_name'] as String;
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Tu perfil', 'Your profile')),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          content: SizedBox(
            width: 360,
            child: Form(
              key: formKey,
              child: TextFormField(
                controller: controller,
                autofocus: true,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: context.tr('Nombre visible', 'Display name'),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? context.tr(
                        'El nombre no puede estar vacío',
                        'Name cannot be empty',
                      )
                    : null,
              ),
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
          .eq('id', userId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('Perfil actualizado.', 'Profile updated.'),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo actualizar el perfil:', 'Could not update profile:')} $error',
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _signOut() async {
    try {
      await _client.auth.signOut();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo cerrar la sesión:', 'Could not sign out:')} $error',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleTrips = _trips
        .where((trip) => (trip['archived_at'] != null) == _showArchived)
        .toList();
    final dateFormat = DateFormat(
      'd MMM yyyy',
      context.isEnglish ? 'en' : 'es',
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Mis viajes', 'My trips')),
        actions: [
          const LanguageToggle(),
          if (_isSuperuser)
            IconButton(
              tooltip: context.tr('Administración', 'Administration'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AdminPage()),
              ),
              icon: const Icon(Icons.admin_panel_settings_outlined),
            ),
          IconButton(
            tooltip: context.tr('Editar perfil', 'Edit profile'),
            onPressed: _editProfile,
            icon: const Icon(Icons.account_circle_outlined),
          ),
          IconButton(
            tooltip: context.tr('Aceptar invitación', 'Accept invitation'),
            onPressed: _acceptInvitation,
            icon: const Icon(Icons.mark_email_unread_outlined),
          ),
          IconButton(
            tooltip: context.tr('Cerrar sesión', 'Sign out'),
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createTrip,
        icon: const Icon(Icons.add),
        label: Text(context.tr('Nuevo viaje', 'New trip')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(context.tr('Activos', 'Active')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(context.tr('Archivados', 'Archived')),
                ),
              ],
              selected: {_showArchived},
              onSelectionChanged: (selection) =>
                  setState(() => _showArchived = selection.first),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _LoadError(error: _error!, onRetry: _loadTrips)
                : visibleTrips.isEmpty
                ? Center(
                    child: Text(
                      _showArchived
                          ? context.tr(
                              'No hay viajes archivados.',
                              'There are no archived trips.',
                            )
                          : context.tr(
                              'Aún no participas en ningún viaje.',
                              "You haven't joined any trips yet.",
                            ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadTrips,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                      itemCount: visibleTrips.length,
                      itemBuilder: (context, index) {
                        final trip = visibleTrips[index];
                        return Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              child: Icon(Icons.flight_takeoff),
                            ),
                            title: Text(trip['title'] as String),
                            subtitle: Text(
                              '${trip['destination']} · '
                              '${dateFormat.format(DateTime.parse(trip['start_date'] as String))} - '
                              '${dateFormat.format(DateTime.parse(trip['end_date'] as String))}\n'
                              '${context.tr('Rol:', 'Role:')} ${_roleLabel(trip['role'] as String)}',
                            ),
                            isThreeLine: true,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => TripDetailPage(trip: trip),
                                ),
                              );
                              await _loadTrips();
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CreateTripDialog extends StatefulWidget {
  const _CreateTripDialog();

  @override
  State<_CreateTripDialog> createState() => _CreateTripDialogState();
}

class _CreateTripDialogState extends State<_CreateTripDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _destination = TextEditingController();
  final _description = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _destination.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? _start ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) {
      setState(() {
        if (start) {
          _start = picked;
          if (_end != null && _end!.isBefore(picked)) _end = picked;
        } else {
          _end = picked;
        }
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _start == null || _end == null) {
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'create_trip',
        params: {
          'p_title': _title.text.trim(),
          'p_destination': _destination.text.trim(),
          'p_start_date': _start!.toIso8601String().substring(0, 10),
          'p_end_date': _end!.toIso8601String().substring(0, 10),
          'p_description': _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo crear el viaje:', 'Could not create trip:')} $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatter = DateFormat('d MMM yyyy', context.isEnglish ? 'en' : 'es');
    return AlertDialog(
      title: Text(context.tr('Crear viaje', 'Create trip')),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _title,
                  decoration: InputDecoration(
                    labelText: context.tr('Título', 'Title'),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? context.tr('Introduce un título', 'Enter a title')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _destination,
                  decoration: InputDecoration(
                    labelText: context.tr('Destino', 'Destination'),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? context.tr(
                          'Introduce un destino',
                          'Enter a destination',
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Descripción (opcional)',
                      'Description (optional)',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _pickDate(start: true),
                        child: Text(
                          _start == null
                              ? context.tr('Inicio *', 'Start *')
                              : formatter.format(_start!),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _pickDate(start: false),
                        child: Text(
                          _end == null
                              ? context.tr('Fin *', 'End *')
                              : formatter.format(_end!),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_start == null || _end == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        context.tr(
                          'Selecciona las fechas del viaje.',
                          'Select the trip dates.',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(context.tr('Cancelar', 'Cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(context.tr('Crear', 'Create')),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr(
              'No se pudieron cargar los viajes.',
              'Could not load trips.',
            ),
          ),
          const SizedBox(height: 4),
          Text('$error', textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Reintentar', 'Retry')),
          ),
        ],
      ),
    ),
  );
}
