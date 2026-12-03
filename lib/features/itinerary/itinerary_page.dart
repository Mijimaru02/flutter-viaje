import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_language.dart';

class ItineraryPage extends StatefulWidget {
  const ItineraryPage({super.key, required this.trip});

  final Map<String, dynamic> trip;

  @override
  State<ItineraryPage> createState() => _ItineraryPageState();
}

class _ItineraryPageState extends State<ItineraryPage>
    with WidgetsBindingObserver {
  Map<String, String> get _categories => {
    'transporte': context.tr('Transporte', 'Transport'),
    'alojamiento': context.tr('Alojamiento', 'Accommodation'),
    'comida': context.tr('Comida', 'Food'),
    'visita': context.tr('Visita', 'Sightseeing'),
    'tiempo_libre': context.tr('Tiempo libre', 'Free time'),
  };
  DateFormat get _dateFormat =>
      DateFormat('EEEE, d MMMM', context.isEnglish ? 'en' : 'es');
  List<Map<String, dynamic>> _activities = [];
  bool _loading = true;
  Object? _error;
  String? _category;
  late DateTime _selectedDay = DateTime.parse(
    widget.trip['start_date'] as String,
  );
  RealtimeChannel? _channel;
  SupabaseClient get _client => Supabase.instance.client;
  bool get _archived => widget.trip['archived_at'] != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _channel = _client
        .channel('trip-activities-${widget.trip['id']}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'activities',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'trip_id',
            value: widget.trip['id'],
          ),
          callback: (_) => _load(),
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            unawaited(_load());
          }
        });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final channel = _channel;
    if (channel != null) unawaited(_client.removeChannel(channel));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _client
          .from('activities')
          .select()
          .eq('trip_id', widget.trip['id'])
          .order('activity_date')
          .order('start_time');
      if (mounted) {
        setState(() {
          _activities = rows.map(Map<String, dynamic>.from).toList();
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editActivity([Map<String, dynamic>? activity]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _ActivityDialog(
        trip: widget.trip,
        activity: activity,
        initialDate: _selectedDay,
        categories: _categories,
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _chooseDay() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDay,
      firstDate: DateTime.parse(widget.trip['start_date'] as String),
      lastDate: DateTime.parse(widget.trip['end_date'] as String),
    );
    if (selected != null) setState(() => _selectedDay = selected);
  }

  Future<void> _deleteActivity(Map<String, dynamic> activity) async {
    try {
      await _client.from('activities').delete().eq('id', activity['id']);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('No se pudo eliminar la actividad:', 'Could not delete activity:')} $error',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final startDate = DateTime.parse(widget.trip['start_date'] as String);
    final endDate = DateTime.parse(widget.trip['end_date'] as String);
    final selectedDate = _selectedDay.toIso8601String().substring(0, 10);
    final filtered = _activities
        .where(
          (activity) =>
              activity['activity_date'] == selectedDate &&
              (_category == null || activity['category'] == _category),
        )
        .toList();
    final canCreate =
        !_archived &&
        (widget.trip['role'] == 'propietario' ||
            widget.trip['role'] == 'editor');
    return Scaffold(
      floatingActionButton: canCreate
          ? FloatingActionButton(
              onPressed: () => _editActivity(),
              tooltip: context.tr('Añadir actividad', 'Add activity'),
              child: const Icon(Icons.add),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: context.tr('Día anterior', 'Previous day'),
                  onPressed: _selectedDay.isAfter(startDate)
                      ? () => setState(
                          () => _selectedDay = DateTime(
                            _selectedDay.year,
                            _selectedDay.month,
                            _selectedDay.day - 1,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _chooseDay,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      toBeginningOfSentenceCase(
                            _dateFormat.format(_selectedDay),
                          ) ??
                          selectedDate,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: context.tr('Día siguiente', 'Next day'),
                  onPressed: _selectedDay.isBefore(endDate)
                      ? () => setState(
                          () => _selectedDay = DateTime(
                            _selectedDay.year,
                            _selectedDay.month,
                            _selectedDay.day + 1,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String>(
              initialValue: _category ?? '',
              decoration: InputDecoration(
                labelText: context.tr('Filtrar categoría', 'Filter category'),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: '',
                  child: Text(
                    context.tr('Todas las categorías', 'All categories'),
                  ),
                ),
                ..._categories.entries.map(
                  (entry) => DropdownMenuItem<String>(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
                ),
              ],
              onChanged: (value) => setState(
                () => _category = value == null || value.isEmpty ? null : value,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _errorView()
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      _category == null
                          ? context.tr(
                              'No hay actividades para este día.',
                              'No activities for this day.',
                            )
                          : context.tr(
                              'No hay actividades de esta categoría.',
                              'No activities in this category.',
                            ),
                      textAlign: TextAlign.center,
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                          child: Text(
                            toBeginningOfSentenceCase(
                                  _dateFormat.format(_selectedDay),
                                ) ??
                                selectedDate,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        ...filtered.map(_activityTile),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _errorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr(
              'No se pudo cargar la agenda.',
              'Could not load itinerary.',
            ),
          ),
          Text('$_error', textAlign: TextAlign.center),
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Reintentar', 'Retry')),
          ),
        ],
      ),
    ),
  );

  Widget _activityTile(Map<String, dynamic> activity) {
    final canEdit =
        !_archived &&
        (widget.trip['role'] == 'propietario' ||
            activity['created_by'] == _client.auth.currentUser?.id);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.schedule),
        title: Text(activity['title'] as String),
        subtitle: Text(
          '${(activity['start_time'] as String).substring(0, 5)}'
          '${activity['end_time'] == null ? '' : ' - ${(activity['end_time'] as String).substring(0, 5)}'}'
          ' · ${_categories[activity['category']] ?? activity['category']}'
          '${activity['address'] == null ? '' : '\n${activity['address']}'}',
        ),
        isThreeLine: activity['address'] != null,
        onTap: canEdit ? () => _editActivity(activity) : null,
        trailing: canEdit
            ? IconButton(
                tooltip: context.tr('Eliminar actividad', 'Delete activity'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteActivity(activity),
              )
            : null,
      ),
    );
  }
}

class _ActivityDialog extends StatefulWidget {
  const _ActivityDialog({
    required this.trip,
    required this.activity,
    required this.initialDate,
    required this.categories,
  });

  final Map<String, dynamic> trip;
  final Map<String, dynamic>? activity;
  final DateTime initialDate;
  final Map<String, String> categories;

  @override
  State<_ActivityDialog> createState() => _ActivityDialogState();
}

class _ActivityDialogState extends State<_ActivityDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(
    text: widget.activity?['title'] as String? ?? '',
  );
  late final _address = TextEditingController(
    text: widget.activity?['address'] as String? ?? '',
  );
  late final _notes = TextEditingController(
    text: widget.activity?['notes'] as String? ?? '',
  );
  late DateTime _date = widget.activity == null
      ? widget.initialDate
      : DateTime.parse(widget.activity!['activity_date'] as String);
  late TimeOfDay _start = widget.activity == null
      ? const TimeOfDay(hour: 9, minute: 0)
      : _parseTime(widget.activity!['start_time'] as String);
  TimeOfDay? _end;
  late String _category = widget.activity?['category'] as String? ?? 'visita';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final end = widget.activity?['end_time'] as String?;
    if (end != null) _end = _parseTime(end);
  }

  static TimeOfDay _parseTime(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  @override
  void dispose() {
    _title.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.parse(widget.trip['start_date'] as String),
      lastDate: DateTime.parse(widget.trip['end_date'] as String),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<TimeOfDay?> _chooseTime(TimeOfDay initial) =>
      showTimePicker(context: context, initialTime: initial);

  String _timeString(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:00';

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_end != null &&
        (_end!.hour < _start.hour ||
            (_end!.hour == _start.hour && _end!.minute <= _start.minute))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'La hora de fin debe ser posterior al inicio.',
              'The end time must be after the start time.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final payload = {
        'title': _title.text.trim(),
        'activity_date': _date.toIso8601String().substring(0, 10),
        'start_time': _timeString(_start),
        'end_time': _end == null ? null : _timeString(_end!),
        'category': _category,
        'address': _address.text.trim().isEmpty ? null : _address.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      };
      final table = Supabase.instance.client.from('activities');
      if (widget.activity == null) {
        await table.insert({
          ...payload,
          'trip_id': widget.trip['id'],
          'created_by': Supabase.instance.client.auth.currentUser!.id,
        });
      } else {
        await table.update(payload).eq('id', widget.activity!['id']);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('No se pudo guardar la actividad:', 'Could not save activity:')} $error',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat(
      'd MMM yyyy',
      context.isEnglish ? 'en' : 'es',
    );
    return AlertDialog(
      title: Text(
        widget.activity == null
            ? context.tr('Nueva actividad', 'New activity')
            : context.tr('Editar actividad', 'Edit activity'),
      ),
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
                      ? context.tr('Campo obligatorio', 'Required field')
                      : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: InputDecoration(
                    labelText: context.tr('Categoría', 'Category'),
                  ),
                  items: widget.categories.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _category = value);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : _chooseDate,
                        child: Text(dateFormat.format(_date)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                final time = await _chooseTime(_start);
                                if (time != null) setState(() => _start = time);
                              },
                        child: Text(
                          '${context.tr('Inicio', 'Start')} ${_start.format(context)}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (_end == null) {
                                  setState(() => _end = _start);
                                }
                                final time = await _chooseTime(_end ?? _start);
                                if (time != null) setState(() => _end = time);
                              },
                        child: Text(
                          _end == null
                              ? context.tr('Fin opcional', 'End time optional')
                              : '${context.tr('Fin', 'End')} ${_end!.format(context)}',
                        ),
                      ),
                    ),
                  ],
                ),
                if (_end != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() => _end = null),
                      child: Text(
                        context.tr('Quitar hora de fin', 'Remove end time'),
                      ),
                    ),
                  ),
                TextFormField(
                  controller: _address,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Dirección (opcional)',
                      'Address (optional)',
                    ),
                  ),
                ),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Notas (opcional)',
                      'Notes (optional)',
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
              : Text(context.tr('Guardar', 'Save')),
        ),
      ],
    );
  }
}
