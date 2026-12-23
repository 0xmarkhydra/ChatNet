import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/soco_skeleton.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';

/// DC-04: Saved Places collection synced with `/api/places/saved`.
class SavedPlacesScreen extends StatefulWidget {
  const SavedPlacesScreen({super.key, required this.api});

  final Api api;

  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  static const _categories = [
    'all',
    'food',
    'cafe',
    'hotel',
    'attraction',
    'shop',
    'other',
  ];

  List<Json> _places = [];
  String _category = 'all';
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    if (widget.api.isDemo) {
      setState(() {
        _places = [
          {
            'id': 1,
            'name': 'Cafe Workshop',
            'category': 'cafe',
            'address': '27 Ngô Đức Kế, Q.1, TP.HCM',
            'note': 'Cà phê thủ công yên tĩnh',
          },
          {
            'id': 2,
            'name': 'Bún chả Hương Liên',
            'category': 'food',
            'address': '24 Lê Văn Hưu, Hà Nội',
            'note': 'Nên đi trước 11h30',
          },
        ];
        _loading = false;
      });
      return;
    }
    try {
      final raw = await widget.api.request('GET', '/api/places/saved');
      if (!mounted) return;
      setState(() {
        _places = objects(raw);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _addPlace() async {
    final nameCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var category = 'food';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => AlertDialog(
          title: Text(tr(dialogContext, 'places.addTitle')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: tr(dialogContext, 'places.name'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: addressCtrl,
                  decoration: InputDecoration(
                    labelText: tr(dialogContext, 'places.address'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: tr(dialogContext, 'places.note'),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in _categories.where((e) => e != 'all'))
                      ChoiceChip(
                        label: Text(tr(dialogContext, 'places.cat.$c')),
                        selected: category == c,
                        onSelected: (_) => setLocal(() => category = c),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr(dialogContext, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr(dialogContext, 'places.save')),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final address = addressCtrl.text.trim();
    final note = noteCtrl.text.trim();
    nameCtrl.dispose();
    addressCtrl.dispose();
    noteCtrl.dispose();
    if (saved != true || name.isEmpty || !mounted) return;
    if (widget.api.isDemo) {
      setState(
        () => _places = [
          {
            'id': DateTime.now().millisecondsSinceEpoch,
            'name': name,
            'category': category,
            'address': address,
            'note': note,
          },
          ..._places,
        ],
      );
      return;
    }
    try {
      final created = object(
        await widget.api.request('POST', '/api/places/saved', {
          'name': name,
          'category': category,
          'address': address,
          'note': note,
        }),
      );
      if (mounted) setState(() => _places = [created, ..._places]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr(context, 'places.saveFailed'))),
        );
      }
    }
  }

  Future<void> _deletePlace(Json place) async {
    final id = (place['id'] as num?)?.toInt();
    if (id == null) return;
    if (!widget.api.isDemo) {
      try {
        await widget.api.request('DELETE', '/api/places/saved/$id');
      } catch (_) {
        return;
      }
    }
    if (mounted) {
      setState(() => _places.removeWhere((p) => p['id'] == id));
    }
  }

  static (IconData, Color) _look(String category) => switch (category) {
    'food' => (LucideIcons.utensils, SovoTileColors.orange),
    'cafe' => (LucideIcons.coffee, SovoTileColors.amber),
    'hotel' => (LucideIcons.building2, SovoTileColors.violet),
    'attraction' => (LucideIcons.landmark, SovoTileColors.sky),
    'shop' => (LucideIcons.shoppingBag, SovoTileColors.teal),
    _ => (LucideIcons.mapPin, SovoTileColors.blue),
  };

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final visible = _category == 'all'
        ? _places
        : _places.where((p) => p['category'] == _category).toList();
    return Scaffold(
      backgroundColor: sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'places.title'),
        subtitle: _loading || _failed
            ? ''
            : tr(
                context,
                'places.count',
              ).replaceAll('{count}', '${_places.length}'),
        actions: [
          IconButton(
            key: const ValueKey('saved-places-add'),
            tooltip: tr(context, 'places.addTitle'),
            onPressed: _addPlace,
            icon: const AppIcon(LucideIcons.plus),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  for (final c in _categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('places-cat-$c'),
                        label: Text(tr(context, 'places.cat.$c')),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const SocoInboxSkeletonList(count: 4)
                  : _failed
                  ? Center(
                      child: TextButton(
                        onPressed: _load,
                        child: Text(tr(context, 'common.retry')),
                      ),
                    )
                  : visible.isEmpty
                  ? Center(
                      child: Text(
                        tr(context, 'places.empty'),
                        style: TextStyle(color: sovo.text2),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: SocoTokens.space2),
                      itemBuilder: (context, index) {
                        final place = visible[index];
                        final name = place['name']?.toString() ?? '';
                        final address = place['address']?.toString() ?? '';
                        final note = place['note']?.toString() ?? '';
                        final cat = place['category']?.toString() ?? 'other';
                        final (icon, tile) = _look(cat);
                        return SovoCard(
                          key: ValueKey('saved-place-${place['id']}'),
                          child: SovoRow(
                            icon: icon,
                            color: tile,
                            title: name,
                            subtitle: [
                              tr(context, 'places.cat.$cat'),
                              if (address.isNotEmpty) address,
                              if (note.isNotEmpty) note,
                            ].join(' · '),
                            trailing: IconButton(
                              tooltip: tr(context, 'places.delete'),
                              style: IconButton.styleFrom(
                                minimumSize: const Size.square(
                                  SocoTokens.touch,
                                ),
                                backgroundColor: Colors.transparent,
                                foregroundColor: sovo.text2,
                              ),
                              onPressed: () => _deletePlace(place),
                              icon: const AppIcon(LucideIcons.trash2, size: 18),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
