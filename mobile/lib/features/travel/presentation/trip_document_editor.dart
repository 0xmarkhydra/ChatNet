import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/trip_records.dart';
import 'travel_widgets.dart';

const _kinds = ['ticket', 'hotel', 'insurance', 'other'];
const _maxBytes = 10 * 1024 * 1024;

/// Adds or edits a ticket or booking. Pops true when the caller must reload.
class TripDocumentEditor extends StatefulWidget {
  const TripDocumentEditor({super.key, required this.records, this.document});

  final TripRecords records;
  final Json? document;

  @override
  State<TripDocumentEditor> createState() => _TripDocumentEditorState();
}

class _TripDocumentEditorState extends State<TripDocumentEditor> {
  late final Json? _old = widget.document;
  late final _name = TextEditingController(text: '${_old?['name'] ?? ''}');
  late final _code = TextEditingController(
    text: '${_old?['bookingCode'] ?? ''}',
  );
  late String _kind = '${_old?['kind'] ?? _kinds.first}';
  late DateTime? _when = DateTime.tryParse('${_old?['eventAt']}')?.toLocal();
  late bool _shared = _old?['shared'] == true;
  late String _fileName = _old?['attachment'] == null
      ? ''
      : '${object(_old!['attachment'])['name']}';
  ({String name, Uint8List bytes})? _file;
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _when ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when ?? now),
    );
    if (time == null || !mounted) return;
    setState(
      () => _when = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _pickFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final fits =
          bytes.isNotEmpty &&
          bytes.length <= _maxBytes &&
          RegExp(
            r'\.(pdf|jpe?g|png)$',
            caseSensitive: false,
          ).hasMatch(file.name);
      setState(() {
        _error = fits ? '' : tr(context, 'tripDocs.fileRejected');
        if (!fits) return;
        _file = (name: file.name, bytes: bytes);
        _fileName = file.name;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = tr(context, 'tripDocs.fileRejected'));
      }
    }
  }

  Future<void> _run(Future<void> Function() write) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await write();
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr(context, switch (error.status) {
          400 || 413 when _file != null => 'tripDocs.fileRejected',
          // No answer: a new document may exist already.
          null when _old == null => 'tripDocs.saveUnknown',
          _ => 'travelHub.saveFailed',
        });
      });
    }
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = tr(context, 'tripDocs.nameMissing'));
      return;
    }
    _run(
      () => widget.records.saveDocument(
        {
          'kind': _kind,
          'name': _name.text.trim(),
          'eventAt': _when?.toUtc().toIso8601String(),
          'bookingCode': _code.text.trim(),
          'shared': _shared,
          'clearAttachment': _old?['attachment'] != null && _fileName.isEmpty,
        },
        id: _old == null ? null : '${_old['id']}',
        file: _file,
      ),
    );
  }

  Future<void> _delete() async {
    final yes = await travelConfirm(
      context,
      title: tr(context, 'tripDocs.delete'),
      text: fill(tr(context, 'tripDocs.deleteConfirm'), {
        'name': _old!['name'],
      }),
      action: tr(context, 'tripDocs.delete'),
    );
    if (yes && mounted) await _run(() => widget.records.deleteDocument(_old));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: SocoTokens.space3);
    final when = _when;
    return Scaffold(
      key: const ValueKey('trip-document-editor'),
      backgroundColor: context.sovo.bg,
      resizeToAvoidBottomInset: false,
      appBar: SkyAppBar(
        title: tr(context, _old == null ? 'tripDocs.add' : 'tripDocs.edit'),
        actions: [
          if (_old != null)
            IconButton(
              key: const ValueKey('trip-document-delete'),
              tooltip: tr(context, 'tripDocs.delete'),
              onPressed: _busy ? null : _delete,
              icon: const AppIcon(LucideIcons.trash2),
            ),
        ],
      ),
      bottomNavigationBar: SovoBottomBar(
        child: FilledButton(
          key: const ValueKey('trip-document-save'),
          onPressed: _busy ? null : _save,
          child: Text(tr(context, _busy ? 'common.loading' : 'common.save')),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          SovoSegmented<String>(
            items: {
              for (final kind in _kinds)
                kind: tr(context, 'tripDocs.kind.$kind'),
            },
            value: _kind,
            onChanged: (kind) => setState(() => _kind = kind),
          ),
          gap,
          TextField(
            key: const ValueKey('trip-document-name'),
            controller: _name,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: tr(context, 'tripDocs.name'),
              counterText: '',
            ),
          ),
          gap,
          TextField(
            controller: _code,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: tr(context, 'tripDocs.code'),
              counterText: '',
            ),
          ),
          gap,
          TravelPickField(
            label: tr(context, 'tripDocs.when'),
            value: when == null
                ? ''
                : '${MaterialLocalizations.of(context).formatShortDate(when)}, ${TimeOfDay.fromDateTime(when).format(context)}',
            onTap: _pickWhen,
            trailing: when == null
                ? null
                : IconButton(
                    tooltip: tr(context, 'tripDocs.clearWhen'),
                    onPressed: () => setState(() => _when = null),
                    icon: const AppIcon(LucideIcons.x),
                  ),
          ),
          gap,
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  key: const ValueKey('trip-document-file'),
                  icon: LucideIcons.paperclip,
                  color: SovoTileColors.violet,
                  title: _fileName.isEmpty
                      ? tr(context, 'tripDocs.attach')
                      : _fileName,
                  subtitle: tr(context, 'tripDocs.attachHint'),
                  onTap: _busy ? null : _pickFile,
                  trailing: _fileName.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr(context, 'tripDocs.removeFile'),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.transparent,
                          ),
                          onPressed: () => setState(() {
                            _file = null;
                            _fileName = '';
                          }),
                          icon: const AppIcon(LucideIcons.x),
                        ),
                ),
                SovoRow(
                  icon: LucideIcons.users,
                  color: SovoTileColors.teal,
                  title: tr(context, 'tripDocs.shared'),
                  subtitle: tr(context, 'tripDocs.sharedHint'),
                  onTap: () => setState(() => _shared = !_shared),
                  trailing: Switch(
                    value: _shared,
                    onChanged: (value) => setState(() => _shared = value),
                  ),
                ),
              ],
            ),
          ),
          gap,
          Text(
            tr(context, 'tripDocs.passportHint'),
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: context.sovo.text2,
            ),
          ),
          if (_error.isNotEmpty) TravelErrorText(_error),
        ],
      ),
    );
  }
}
