import 'package:flutter/material.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';

import '../../../api.dart';
import '../../../theme.dart';

/// 01b Inbox folder management. CRUD uses /api/conversation-categories.
/// Order is kept locally only (TODO: persist order, see docs/mobile/MOBILE_DESIGN_GAPS.md).
class InboxFoldersScreen extends StatefulWidget {
  const InboxFoldersScreen({super.key, required this.api});
  final Api api;

  @override
  State<InboxFoldersScreen> createState() => _InboxFoldersScreenState();
}

class _InboxFoldersScreenState extends State<InboxFoldersScreen> {
  final input = TextEditingController();
  List<Json> folders = [];
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = objects(
        await widget.api.request('GET', '/api/conversation-categories'),
      );
      if (mounted) setState(() => folders = list);
    } catch (value) {
      if (mounted) setState(() => error = value.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _add() async {
    final name = input.text.trim();
    if (name.isEmpty) return;
    try {
      await widget.api.request('POST', '/api/conversation-categories', {
        'name': name,
        'color': 'blue',
      });
      input.clear();
      await _load();
    } catch (value) {
      _toast(value.toString());
    }
  }

  Future<void> _delete(Json folder) async {
    try {
      await widget.api.request(
        'DELETE',
        '/api/conversation-categories/${folder['id']}',
      );
      await _load();
    } catch (value) {
      _toast(value.toString());
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    final muted = dark ? SocoDarkColors.muted : socoMuted;
    final danger = dark ? SocoDarkColors.reactionLike : socoRed;
    return Scaffold(
      key: const ValueKey('inbox-folders-screen'),
      backgroundColor: canvas,
      appBar: AppBar(
        backgroundColor: canvas,
        title: const Text('Thư mục hội thoại'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                Text(
                  'Chỉ bạn nhìn thấy các thư mục này. Kéo thả để đổi thứ tự hiển thị trên thanh lọc.',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                if (error.isNotEmpty)
                  Text(error, style: TextStyle(color: danger)),
                Material(
                  color: dark ? SocoDarkColors.surface : Colors.white,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(
                      color: dark ? SocoDarkColors.line : socoLine,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: true,
                    onReorder: (from, to) => setState(() {
                      if (to > from) to--;
                      folders.insert(to, folders.removeAt(from));
                    }),
                    children: [
                      for (final f in folders)
                        ListTile(
                          key: ValueKey('folder-${f['id']}'),
                          title: Text(
                            '${f['name']}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          trailing: Padding(
                            padding: const EdgeInsets.only(right: 28),
                            child: IconButton(
                              tooltip: 'Xóa',
                              icon: AppIcon(LucideIcons.trash2, color: danger),
                              onPressed: () => _delete(f),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('folder-name-input'),
                        controller: input,
                        onSubmitted: (_) => _add(),
                        decoration: const InputDecoration(
                          hintText: 'Tạo thư mục mới',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const ValueKey('folder-add'),
                      onPressed: _add,
                      child: const Text('Thêm'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Nhấn giữ hội thoại bất kỳ để chọn "Chuyển vào thư mục".',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
    );
  }
}
