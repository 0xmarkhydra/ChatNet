import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../profile/profile.dart';
import '../data/trip_records.dart';
import 'travel_widgets.dart';
import 'trip_document_editor.dart';

/// TV-06 Tickets, bookings and the packing list of one trip.
class TripDocumentsPanel extends StatefulWidget {
  const TripDocumentsPanel({super.key, required this.api, required this.trip});

  final Api api;
  final Json trip;

  @override
  State<TripDocumentsPanel> createState() => _TripDocumentsPanelState();
}

class _TripDocumentsPanelState extends State<TripDocumentsPanel> {
  late final _records = TripRecords(widget.api, widget.trip);
  final _item = TextEditingController();
  List<Json>? _documents, _packing;
  bool _busy = true, _failed = false, _adding = false;
  String _newItemId = TravelTrips.newId();
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _item.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final (documents, packing) = await (
        _records.documents(),
        _records.packing(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _documents = documents;
        _packing = packing;
      });
    } catch (_) {
      // Rows from an earlier load stay visible under the notice.
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([Json? document]) async {
    final reload = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            TripDocumentEditor(records: _records, document: document),
      ),
    );
    if (reload == true && mounted) await _load();
  }

  Future<void> _open(Json document) async {
    if (_opening != null) return;
    final file = object(document['attachment']);
    final box = context.findRenderObject() as RenderBox?;
    setState(() => _opening = '${document['id']}');
    try {
      final bytes = await _records.openFile(document);
      if (!mounted) return;
      if ('${file['contentType']}'.startsWith('image/')) {
        await showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            child: Stack(
              children: [
                InteractiveViewer(
                  child: Image.memory(
                    bytes,
                    errorBuilder: (context, _, _) =>
                        TravelNotice(tr(context, 'tripDocs.openFailed')),
                  ),
                ),
                PositionedDirectional(
                  top: SocoTokens.space2,
                  end: SocoTokens.space2,
                  child: IconButton.filled(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const AppIcon(LucideIcons.x),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                bytes,
                mimeType: '${file['contentType']}',
                name: '${file['name']}',
              ),
            ],
            fileNameOverrides: ['${file['name']}'],
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      }
    } catch (_) {
      if (mounted) travelSnack(context, tr(context, 'tripDocs.openFailed'));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _addItem() async {
    final name = _item.text.trim();
    if (name.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      await _records.savePacking(_newItemId, {'name': name});
      if (!mounted) return;
      setState(() {
        _packing = [
          ...?_packing,
          {'id': _newItemId, 'name': name, 'packed': false},
        ];
        _newItemId = TravelTrips.newId();
        _item.clear();
      });
    } catch (_) {
      if (mounted) travelSnack(context, tr(context, 'travelHub.saveFailed'));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// Shows the change at once and takes it back when the server refuses it.
  Future<void> _toggle(Json item) async {
    final packed = item['packed'] == true;
    setState(() => item['packed'] = !packed);
    try {
      await _records.savePacking('${item['id']}', {'packed': !packed});
    } catch (_) {
      if (!mounted) return;
      setState(() => item['packed'] = packed);
      travelSnack(context, tr(context, 'travelHub.saveFailed'));
    }
  }

  Future<void> _removeItem(Json item) async {
    final before = _packing!;
    setState(() => _packing = [...before]..remove(item));
    try {
      await _records.deletePacking('${item['id']}');
    } catch (_) {
      if (!mounted) return;
      travelSnack(context, tr(context, 'travelHub.saveFailed'));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final documents = _documents, packing = _packing;
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(SocoTokens.space4),
              children: [
                if (_failed)
                  TravelNotice(
                    tr(context, 'travelHub.planFailed'),
                    onRetry: _load,
                  ),
                if (documents != null && documents.isEmpty)
                  TravelNotice(tr(context, 'tripDocs.empty')),
                if (documents != null && documents.isNotEmpty)
                  SovoCard(
                    child: Column(
                      children: [for (final d in documents) _document(d)],
                    ),
                  ),
                if (packing != null) ..._packingList(packing),
              ],
            ),
          ),
        ),
        if (documents != null)
          SovoBottomBar(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('trip-document-add'),
                onPressed: _edit,
                icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
                label: Text(tr(context, 'tripDocs.add')),
              ),
            ),
          ),
      ],
    );
  }

  Widget _document(Json document) {
    final (icon, color) = switch (document['kind']) {
      'ticket' => (LucideIcons.ticket, SovoTileColors.violet),
      'hotel' => (LucideIcons.bed, SovoTileColors.sky),
      'insurance' => (LucideIcons.shieldCheck, SovoTileColors.teal),
      _ => (LucideIcons.fileText, SovoTileColors.slate),
    };
    final when = DateTime.tryParse('${document['eventAt']}')?.toLocal();
    final local = MaterialLocalizations.of(context);
    final code = '${document['bookingCode'] ?? ''}';
    final mine = asId(document['creatorId']) == _records.me;
    final hasFile = document['attachment'] != null;
    return SovoRow(
      key: ValueKey('trip-document-${document['id']}'),
      icon: icon,
      color: color,
      title: '${document['name']}',
      subtitle: [
        tr(context, 'tripDocs.kind.${document['kind']}'),
        if (when != null)
          '${local.formatShortMonthDay(when)}, ${TimeOfDay.fromDateTime(when).format(context)}',
        if (code.isNotEmpty) code,
        if (document['shared'] == true) tr(context, 'tripDocs.sharedShort'),
      ].join(' · '),
      onTap: mine
          ? () => _edit(document)
          : hasFile
          ? () => _open(document)
          : null,
      trailing: hasFile
          ? IconButton(
              key: ValueKey('trip-document-open-${document['id']}'),
              tooltip: tr(context, 'tripDocs.openFile'),
              style: IconButton.styleFrom(backgroundColor: Colors.transparent),
              onPressed: _opening == null ? () => _open(document) : null,
              icon: AppIcon(
                _opening == '${document['id']}'
                    ? LucideIcons.loaderCircle
                    : LucideIcons.paperclip,
                color: context.sovo.accent,
                size: SocoTokens.iconMd,
              ),
            )
          : null,
    );
  }

  List<Widget> _packingList(List<Json> packing) => [
    SovoSectionTitle(
      [
        tr(context, 'tripDocs.packing'),
        if (packing.isNotEmpty)
          fill(tr(context, 'tripDocs.packedCount'), {
            'n': packing.where((i) => i['packed'] == true).length,
            'total': packing.length,
          }),
      ].join(' · '),
    ),
    SovoCard(
      child: Column(
        children: [
          for (final item in packing)
            SovoRow(
              key: ValueKey('trip-packing-${item['id']}'),
              leading: SovoCheckMark(selected: item['packed'] == true),
              title: '${item['name']}',
              onTap: () => _toggle(item),
              trailing: IconButton(
                tooltip: tr(context, 'tripDocs.removeItem'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                ),
                onPressed: () => _removeItem(item),
                icon: AppIcon(
                  LucideIcons.x,
                  color: context.sovo.text3,
                  size: SocoTokens.iconMd,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(SocoTokens.space3),
            child: TextField(
              key: const ValueKey('trip-packing-new'),
              controller: _item,
              maxLength: 120,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _addItem(),
              decoration: InputDecoration(
                labelText: tr(context, 'tripDocs.addItem'),
                counterText: '',
                suffixIcon: IconButton(
                  key: const ValueKey('trip-packing-add'),
                  tooltip: tr(context, 'tripDocs.addItem'),
                  onPressed: _adding ? null : _addItem,
                  icon: const AppIcon(LucideIcons.plus),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ];
}
