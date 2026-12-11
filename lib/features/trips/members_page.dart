import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_language.dart';
import '../../app_feedback.dart';

class _InviteMemberDialog extends StatefulWidget {
  const _InviteMemberDialog();

  @override
  State<_InviteMemberDialog> createState() => _InviteMemberDialogState();
}

class _InviteMemberDialogState extends State<_InviteMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  String _role = 'editor';

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Invitar miembro', 'Invite member')),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: context.tr('Correo', 'Email'),
              ),
              validator: (value) =>
                  value == null ||
                      !RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(value.trim())
                  ? context.tr(
                      'Introduce un correo válido',
                      'Enter a valid email address',
                    )
                  : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: InputDecoration(
                labelText: context.tr('Permiso', 'Permission'),
              ),
              items: [
                DropdownMenuItem(value: 'editor', child: Text('Editor')),
                DropdownMenuItem(
                  value: 'lector',
                  child: Text(context.tr('Lector', 'Viewer')),
                ),
              ],
              onChanged: (value) => setState(() => _role = value ?? _role),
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
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, {
                'email': _emailController.text.trim(),
                'role': _role,
              });
            }
          },
          child: Text(context.tr('Crear invitación', 'Create invitation')),
        ),
      ],
    );
  }
}

class MembersPage extends StatefulWidget {
  const MembersPage({super.key, required this.trip});

  final Map<String, dynamic> trip;

  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  bool _loading = true;
  bool _inviting = false;
  Object? _error;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _invitations = [];

  SupabaseClient get _client => Supabase.instance.client;
  bool get _isOwner => widget.trip['role'] == 'propietario';
  bool get _archived => widget.trip['archived_at'] != null;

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
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await _client
          .from('trip_members')
          .select('user_id,role,joined_at,profiles(display_name)')
          .eq('trip_id', widget.trip['id']);
      final invitations = _isOwner
          ? await _client
                .from('trip_invitations')
                .select('id,email,role,expires_at,used_at,revoked_at')
                .eq('trip_id', widget.trip['id'])
                .order('created_at', ascending: false)
          : <Map<String, dynamic>>[];
      if (mounted) {
        setState(() {
          _members = members.map(Map<String, dynamic>.from).toList();
          _invitations = invitations.map(Map<String, dynamic>.from).toList();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _invite() async {
    final invite = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => const _InviteMemberDialog(),
    );
    if (invite == null) return;
    if (mounted) setState(() => _inviting = true);
    try {
      final response = await _client.rpc(
        'create_trip_invitation',
        params: {
          'p_trip_id': widget.trip['id'],
          'p_email': invite['email'],
          'p_role': invite['role'],
        },
      );
      final result = Map<String, dynamic>.from((response as List).first as Map);
      String? emailError;
      try {
        await _client.functions.invoke(
          'send-trip-invitation',
          body: {'token': result['token']},
        );
      } catch (error) {
        emailError = '$error';
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Invitación creada', 'Invitation created')),
          content: SelectableText(
            '${emailError == null ? context.tr('Se ha enviado un correo a', 'An email was sent to') : context.tr('La invitación se creó, pero no se pudo enviar el correo a', 'The invitation was created, but the email could not be sent to')} ${invite['email']}.\n'
            '${emailError == null ? '' : '$emailError\n\n'}'
            '${context.tr('También puedes compartir este código:', 'You can also share this code:')}\n\n${result['token']}\n\n'
            '${context.tr('Caduca:', 'Expires:')} ${DateFormat('d MMM yyyy HH:mm', context.isEnglish ? 'en' : 'es').format(DateTime.parse(result['expires_at'] as String).toLocal())}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Cerrar', 'Close')),
            ),
          ],
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo crear la invitación:', 'Could not create invitation:')} $error',
        );
      }
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  Future<void> _changeRole(String userId, String role) async {
    try {
      await _client
          .from('trip_members')
          .update({'role': role})
          .eq('trip_id', widget.trip['id'])
          .eq('user_id', userId);
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo actualizar el permiso:', 'Could not update permission:')} $error',
        );
      }
    }
  }

  Future<void> _removeMember(String userId, String displayName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Eliminar miembro', 'Remove member')),
        content: Text(
          context.tr(
            '¿Quieres eliminar a $displayName de este viaje?',
            'Do you want to remove $displayName from this trip?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Cancelar', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Eliminar', 'Remove')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _client
          .from('trip_members')
          .delete()
          .eq('trip_id', widget.trip['id'])
          .eq('user_id', userId);
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo eliminar al miembro:', 'Could not remove member:')} $error',
        );
      }
    }
  }

  Future<void> _revoke(String invitationId) async {
    try {
      await _client.rpc(
        'revoke_trip_invitation',
        params: {'p_invitation_id': invitationId},
      );
      await _load();
    } catch (error) {
      if (mounted) {
        showErrorBanner(
          context,
          '${context.tr('No se pudo revocar la invitación:', 'Could not revoke invitation:')} $error',
        );
      }
    }
  }

  String _invitationStatus(Map<String, dynamic> invitation) {
    if (invitation['revoked_at'] != null) {
      return context.tr('Revocada', 'Revoked');
    }
    if (invitation['used_at'] != null) {
      return context.tr('Aceptada', 'Accepted');
    }
    if (DateTime.parse(invitation['expires_at'] as String)
        .isBefore(DateTime.now())) {
      return context.tr('Caducada', 'Expired');
    }
    return context.tr('Pendiente', 'Pending');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${context.tr('No se pudieron cargar los miembros:', 'Could not load members:')} $_error',
            ),
            TextButton(
              onPressed: _load,
              child: Text(context.tr('Reintentar', 'Retry')),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      floatingActionButton: _isOwner && !_archived
          ? FloatingActionButton.extended(
              onPressed: _inviting ? null : _invite,
              icon: const Icon(Icons.person_add_alt),
              label: Text(
                _inviting
                    ? context.tr('Creando…', 'Creating…')
                    : context.tr('Invitar', 'Invite'),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            Text(
              context.tr('Miembros', 'Members'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ..._members.map((member) {
              final profile = member['profiles'] as Map<String, dynamic>?;
              final role = member['role'] as String;
              return ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                title: Text(
                  profile?['display_name'] as String? ??
                      context.tr('Viajero', 'Traveler'),
                ),
                subtitle: Text(
                  '${context.tr('Rol:', 'Role:')} ${_roleLabel(role)}',
                ),
                trailing: _isOwner && !_archived && role != 'propietario'
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButton<String>(
                            value: role,
                            items: [
                              DropdownMenuItem(
                                value: 'editor',
                                child: Text('Editor'),
                              ),
                              DropdownMenuItem(
                                value: 'lector',
                                child: Text(context.tr('Lector', 'Viewer')),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null && value != role) {
                                _changeRole(member['user_id'] as String, value);
                              }
                            },
                          ),
                          IconButton(
                            tooltip: context.tr(
                              'Eliminar miembro',
                              'Remove member',
                            ),
                            icon: const Icon(Icons.person_remove_outlined),
                            onPressed: () => _removeMember(
                              member['user_id'] as String,
                              profile?['display_name'] as String? ??
                                  context.tr('Viajero', 'Traveler'),
                            ),
                          ),
                        ],
                      )
                    : null,
              );
            }),
            if (_isOwner) ...[
              const Divider(height: 32),
              Text(
                context.tr('Invitaciones', 'Invitations'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (_invitations.isEmpty)
                ListTile(
                  title: Text(
                    context.tr('No hay invitaciones.', 'No invitations.'),
                  ),
                ),
              ..._invitations.map((invitation) {
                final status = _invitationStatus(invitation);
                final canRevoke =
                    status == context.tr('Pendiente', 'Pending') && !_archived;
                return ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: Text(invitation['email'] as String),
                  subtitle: Text(
                    '${_roleLabel(invitation['role'] as String)} · $status',
                  ),
                  trailing: canRevoke
                      ? IconButton(
                          tooltip: context.tr('Revocar', 'Revoke'),
                          icon: const Icon(Icons.cancel_outlined),
                          onPressed: () => _revoke(invitation['id'] as String),
                        )
                      : null,
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
