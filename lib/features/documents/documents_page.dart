import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_language.dart';
import '../../supabase_config.dart';

class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key, required this.trip});

  final Map<String, dynamic> trip;

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  List<Map<String, dynamic>> _documents = [];
  bool _loading = true;
  bool _uploading = false;
  double _uploadProgress = 0;
  Object? _error;
  SupabaseClient get _client => Supabase.instance.client;
  bool get _archived => widget.trip['archived_at'] != null;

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
      final rows = await _client
          .from('trip_documents')
          .select()
          .eq('trip_id', widget.trip['id'])
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() {
          _documents = rows.map(Map<String, dynamic>.from).toList();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upload() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    if (!mounted || file == null) return;
    int? fileSize;
    late final List<int> bytes;
    try {
      fileSize = await file.length();
      if (fileSize != null && fileSize > 0 && fileSize <= 10 * 1024 * 1024) {
        bytes = await file.readAsBytes();
      } else {
        bytes = const [];
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          '${context.tr('No se pudo leer el archivo seleccionado:', 'Could not read the selected file:')} $error',
        );
      }
      return;
    }
    if (!mounted) return;
    if (fileSize == null || fileSize < 1 || fileSize > 10 * 1024 * 1024) {
      _showMessage(
        context.tr(
          'El archivo debe ocupar como máximo 10 MB.',
          'The file must be no larger than 10 MB.',
        ),
      );
      return;
    }

    final titleController = TextEditingController(
      text: file.name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
    );
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Título del documento', 'Document title')),
        content: TextField(
          controller: titleController,
          autofocus: true,
          decoration: InputDecoration(labelText: context.tr('Título', 'Title')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Cancelar', 'Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, titleController.text.trim()),
            child: Text(context.tr('Subir', 'Upload')),
          ),
        ],
      ),
    );
    titleController.dispose();
    if (!mounted || title == null || title.isEmpty) return;

    final extension = file.extension?.toLowerCase();
    final mimeType = switch (extension) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => null,
    };
    if (mimeType == null) {
      _showMessage(
        context.tr(
          'Formato no permitido. Usa PDF, JPEG o PNG.',
          'Unsupported format. Use PDF, JPEG, or PNG.',
        ),
      );
      return;
    }

    setState(() {
      _uploading = true;
      _uploadProgress = 0;
    });
    final userId = _client.auth.currentUser!.id;
    final path =
        '${widget.trip['id']}/$userId/${DateTime.now().microsecondsSinceEpoch}.$extension';
    var fileUploaded = false;
    try {
      await _uploadToStorage(path, bytes, mimeType);
      fileUploaded = true;
      try {
        await _client.from('trip_documents').insert({
          'trip_id': widget.trip['id'],
          'created_by': userId,
          'title': title,
          'storage_path': path,
          'mime_type': mimeType,
          'size_bytes': fileSize,
        });
      } catch (metadataError) {
        try {
          await _client.storage.from('trip-documents').remove([path]);
        } catch (cleanupError) {
          throw StateError(
            'No se guardaron los metadatos ($metadataError) y no se pudo '
            'limpiar el archivo ($cleanupError). Ruta pendiente: $path',
          );
        }
        rethrow;
      }
      await _load();
    } catch (error) {
      if (mounted) {
        _showMessage(
          fileUploaded
              ? '${context.tr('No se pudo completar la subida:', 'Upload could not be completed:')} $error'
              : '${context.tr('No se pudo subir el archivo:', 'Could not upload file:')} $error',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadProgress = 0;
        });
      }
    }
  }

  Future<void> _uploadToStorage(
    String path,
    List<int> bytes,
    String mimeType,
  ) async {
    final session = _client.auth.currentSession;
    if (session == null) {
      throw StateError(
        context.tr(
          'Falta una sesión de Supabase.',
          'Supabase session is missing.',
        ),
      );
    }

    final encodedPath = path.split('/').map(Uri.encodeComponent).join('/');
    final url = Uri.parse(
      '${supabaseUrl.replaceFirst(RegExp(r'/$'), '')}'
      '/storage/v1/object/trip-documents/$encodedPath',
    );
    final dio = Dio();
    try {
      await dio.postUri<void>(
        url,
        data: bytes,
        options: Options(
          contentType: mimeType,
          headers: {
            'apikey': supabasePublishableKey,
            'Authorization': 'Bearer ${session.accessToken}',
            'x-upsert': 'false',
          },
        ),
        onSendProgress: (sent, total) {
          if (mounted && total > 0) {
            setState(() => _uploadProgress = sent / total);
          }
        },
      );
    } finally {
      dio.close();
    }
  }

  Future<void> _open(Map<String, dynamic> document) async {
    try {
      final url = await _client.storage
          .from('trip-documents')
          .createSignedUrl(document['storage_path'] as String, 60);
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!opened) {
        throw StateError(
          context.tr(
            'No hay una aplicación disponible para abrirlo.',
            'No application is available to open this file.',
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          '${context.tr('No se pudo abrir el documento:', 'Could not open document:')} $error',
        );
      }
    }
  }

  Future<void> _delete(Map<String, dynamic> document) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Eliminar documento', 'Delete document')),
        content: Text(
          context.tr(
            '¿Quieres eliminar «${document['title']}»?',
            'Do you want to delete “${document['title']}”?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Cancelar', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Eliminar', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final path = document['storage_path'] as String;
    try {
      await _client.from('trip_documents').delete().eq('id', document['id']);
      try {
        await _client.storage.from('trip-documents').remove([path]);
      } catch (error) {
        await _load();
        if (!mounted) return;
        throw StateError(
          '${context.tr('El documento dejó de estar visible, pero el archivo no se pudo eliminar. Ruta pendiente:', 'The document is no longer visible, but its file could not be deleted. Pending path:')} $path ($error)',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        _showMessage(
          '${context.tr('No se pudo completar el borrado:', 'Could not complete deletion:')} $error',
        );
      }
    }
  }

  Future<void> _rename(Map<String, dynamic> document) async {
    final controller = TextEditingController(text: document['title'] as String);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Editar título', 'Edit title')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 160,
          decoration: InputDecoration(labelText: context.tr('Título', 'Title')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Cancelar', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(context.tr('Guardar', 'Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || title == null) return;
    if (title.isEmpty) {
      _showMessage(
        context.tr('El título no puede estar vacío.', 'Title cannot be empty.'),
      );
      return;
    }
    try {
      await _client
          .from('trip_documents')
          .update({'title': title})
          .eq('id', document['id']);
      await _load();
    } catch (error) {
      if (mounted) {
        _showMessage(
          '${context.tr('No se pudo actualizar el título:', 'Could not update title:')} $error',
        );
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final canUpload =
        !_archived &&
        (widget.trip['role'] == 'propietario' ||
            widget.trip['role'] == 'editor');
    return Scaffold(
      floatingActionButton: canUpload
          ? FloatingActionButton.extended(
              onPressed: _uploading ? null : _upload,
              icon: const Icon(Icons.upload_file),
              label: Text(context.tr('Subir documento', 'Upload document')),
            )
          : null,
      body: Column(
        children: [
          if (_uploading) ...[
            LinearProgressIndicator(value: _uploadProgress),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '${context.tr('Subiendo documento…', 'Uploading document…')} ${(_uploadProgress * 100).round()}%',
              ),
            ),
          ],
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${context.tr('No se pudieron cargar los documentos:', 'Could not load documents:')} $_error',
                        ),
                        TextButton(
                          onPressed: _load,
                          child: Text(context.tr('Reintentar', 'Retry')),
                        ),
                      ],
                    ),
                  )
                : _documents.isEmpty
                ? Center(
                    child: Text(
                      context.tr('Aún no hay documentos.', 'No documents yet.'),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: _documents.length,
                      itemBuilder: (context, index) {
                        final document = _documents[index];
                        final createdBy =
                            document['created_by'] ==
                            _client.auth.currentUser?.id;
                        final canDelete =
                            !_archived &&
                            (widget.trip['role'] == 'propietario' || createdBy);
                        return ListTile(
                          leading: Icon(
                            document['mime_type'] == 'application/pdf'
                                ? Icons.picture_as_pdf_outlined
                                : Icons.image_outlined,
                          ),
                          title: Text(document['title'] as String),
                          subtitle: Text(
                            '${DateFormat('d MMM yyyy HH:mm', context.isEnglish ? 'en' : 'es').format(DateTime.parse(document['created_at'] as String).toLocal())}'
                            ' · ${((document['size_bytes'] as int) / 1024).ceil()} KB',
                          ),
                          onTap: () => _open(document),
                          trailing: canDelete
                              ? PopupMenuButton<String>(
                                  onSelected: (action) {
                                    if (action == 'rename') {
                                      _rename(document);
                                    } else {
                                      _delete(document);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    PopupMenuItem(
                                      value: 'rename',
                                      child: Text(
                                        context.tr(
                                          'Editar título',
                                          'Edit title',
                                        ),
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(
                                        context.tr('Eliminar', 'Delete'),
                                      ),
                                    ),
                                  ],
                                )
                              : null,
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
