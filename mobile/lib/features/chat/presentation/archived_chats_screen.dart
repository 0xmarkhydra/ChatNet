import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../presentation/conversation_avatar.dart';
import '../data/chat_records.dart';
import 'widgets/chat_load_state.dart';

/// Conversations the user archived. A new message brings one back by itself.
/// Pops with the conversation to open.
class ArchivedChatsScreen extends StatefulWidget {
  const ArchivedChatsScreen({super.key, required this.api});

  final Api api;

  @override
  State<ArchivedChatsScreen> createState() => _ArchivedChatsScreenState();
}

class _ArchivedChatsScreenState extends State<ArchivedChatsScreen> {
  late final records = ChatRecords(widget.api);
  List<Json>? rooms;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      rooms = await records.archived();
      failed = false;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _restore(Json room) async {
    try {
      await records.setArchived(room['id'], false);
      if (mounted) setState(() => rooms!.remove(room));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'chatx.archiveFailed'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = rooms;
    return Scaffold(
      key: const ValueKey('archived-chats-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(title: tr(context, 'chatx.archived')),
      body: failed
          ? ChatLoadState(tr(context, 'groupAdmin.loadFailed'), onRetry: _load)
          : list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
          ? ChatLoadState(tr(context, 'chatx.archivedEmpty'))
          : ListView(
              padding: const EdgeInsets.all(SocoTokens.space4),
              children: [
                Text(
                  tr(context, 'chatx.archivedHint'),
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    color: context.sovo.text2,
                  ),
                ),
                const SizedBox(height: SocoTokens.space3),
                SovoCard(
                  child: Column(
                    children: [
                      for (final room in list)
                        SovoRow(
                          key: ValueKey('archived-room-${room['id']}'),
                          leading: ConversationAvatarView(
                            room: room,
                            size: 42,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                          title: '${room['name'] ?? ''}',
                          trailing: TextButton(
                            key: ValueKey('archived-restore-${room['id']}'),
                            onPressed: () => _restore(room),
                            child: Text(tr(context, 'chatx.unarchive')),
                          ),
                          onTap: () => Navigator.pop(context, room),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
