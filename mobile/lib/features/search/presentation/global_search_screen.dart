import '../../../core/utils/post_extras.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import '../../../api.dart';
import '../../../localization.dart';
import 'package:soco/features/market/market.dart'
    show formatMarketPrice, MarketProductDetailScreen;
import '../../../models/feed_models.dart';
import '../../../presentation/mobile_header_search.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

enum _Tab { all, messages, people, posts, market }

/// 08b Global search: one query across chats, people, posts and market.
class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({
    super.key,
    required this.api,
    required this.onOpenConversation,
    required this.onOpenFeedPost,
    this.initialQuery = '',
  });

  final Api api;
  final String initialQuery;
  final void Function(Json room) onOpenConversation;
  final ValueChanged<int> onOpenFeedPost;

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final controller = TextEditingController();
  final focus = FocusNode();
  Timer? _debounce;
  int _token = 0;
  _Tab tab = _Tab.all;
  bool busy = false;
  String error = '';
  List<Json> contacts = const [];
  List<Json> messages = const [];
  List<Json> people = const [];
  List<FeedPost> posts = const [];
  List<Json> products = const [];
  List<String> recent = const [];

  @override
  void initState() {
    super.initState();
    controller.text = widget.initialQuery;
    if (widget.initialQuery.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    controller.dispose();
    focus.dispose();
    super.dispose();
  }

  String get query => controller.text.trim();

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _run);
    setState(() {});
  }

  Future<void> _run() async {
    final q = query;
    final token = ++_token;
    if (q.isEmpty) {
      setState(() {
        busy = false;
        error = '';
        contacts = messages = people = products = const [];
        posts = const [];
      });
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final enc = Uri.encodeQueryComponent(q);
    try {
      final results = await Future.wait<dynamic>([
        widget.api.request('GET', '/api/chat/search?q=$enc'),
        widget.api.request(
          'GET',
          '/api/users/search?q=${Uri.encodeQueryComponent(q.replaceFirst('@', ''))}',
        ),
        widget.api.request('GET', '/api/posts?limit=5&q=$enc'),
        widget.api.request('GET', '/api/marketplace/products'),
      ]);
      if (!mounted || token != _token) return;
      final chat = object(results[0]);
      final lower = q.toLowerCase();
      setState(() {
        contacts = objects(chat['contacts']);
        messages = [...objects(chat['messages']), ...objects(chat['files'])];
        people = objects(results[1]);
        posts = objects(results[2]).map(FeedPost.fromJson).toList();
        products = objects(object(results[3])['products'])
            .where(
              (item) =>
                  '${item['title']}'.toLowerCase().contains(lower) ||
                  '${item['description']}'.toLowerCase().contains(lower),
            )
            .take(5)
            .toList();
        busy = false;
        recent = [q, ...recent.where((e) => e != q)].take(6).toList();
      });
    } catch (value) {
      if (!mounted || token != _token) return;
      setState(() {
        busy = false;
        error = value.toString();
      });
    }
  }

  void _openRoom(Json room) {
    Navigator.of(context).pop();
    widget.onOpenConversation(room);
  }

  Future<void> _message(Json person) async {
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': person['username'],
        }),
      );
      if (mounted) _openRoom(room);
    } catch (value) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(value.toString())));
    }
  }

  bool _show(_Tab t) => tab == _Tab.all || tab == t;

  @override
  Widget build(BuildContext context) {
    final empty =
        query.isNotEmpty &&
        !busy &&
        error.isEmpty &&
        contacts.isEmpty &&
        messages.isEmpty &&
        people.isEmpty &&
        posts.isEmpty &&
        products.isEmpty;
    return Scaffold(
      key: const ValueKey('global-search-screen'),
      backgroundColor: socoCanvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: MobileHeaderSearchField(
                      inputKey: const ValueKey('global-search-input'),
                      controller: controller,
                      focusNode: focus,
                      hintText: tr(context, 'search.hint'),
                      onChanged: _changed,
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('global-search-cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(tr(context, 'common.close')),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final t in _Tab.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('global-search-tab-${t.name}'),
                        label: Text(tr(context, 'search.tab.${t.name}')),
                        selected: tab == t,
                        showCheckmark: false,
                        selectedColor: socoBlue,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: socoLine),
                        labelStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tab == t ? Colors.white : socoText,
                        ),
                        onSelected: (_) => setState(() => tab = t),
                      ),
                    ),
                ],
              ),
            ),
            if (busy) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (query.isEmpty && recent.isNotEmpty) _recent(context),
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        error,
                        style: const TextStyle(color: socoRed),
                      ),
                    ),
                  if (empty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          tr(context, 'search.empty'),
                          style: const TextStyle(color: socoMuted),
                        ),
                      ),
                    ),
                  if (_show(_Tab.messages) &&
                      (contacts.isNotEmpty || messages.isNotEmpty))
                    _section(tr(context, 'search.section.chats'), [
                      for (final c in contacts) _contactRow(c),
                      for (final m in messages) _messageRow(m),
                    ]),
                  if (_show(_Tab.people) && people.isNotEmpty)
                    _section(tr(context, 'search.section.people'), [
                      for (final p in people) _personRow(p),
                    ]),
                  if ((_show(_Tab.posts) && posts.isNotEmpty) ||
                      (_show(_Tab.market) && products.isNotEmpty))
                    _section(tr(context, 'search.section.postsMarket'), [
                      if (_show(_Tab.posts))
                        for (final p in posts) _postRow(p),
                      if (_show(_Tab.market))
                        for (final p in products) _productRow(p),
                    ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recent(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: _label(tr(context, 'search.recent'))),
          TextButton(
            onPressed: () => setState(() => recent = const []),
            child: Text(tr(context, 'search.clearHistory')),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in recent)
            ActionChip(
              label: Text(item),
              backgroundColor: Colors.white,
              side: const BorderSide(color: socoLine),
              onPressed: () {
                controller.text = item;
                _run();
              },
            ),
        ],
      ),
    ],
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: socoMuted,
        letterSpacing: .4,
      ),
    ),
  );

  Widget _section(String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(title),
      Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: socoLine),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: rows),
      ),
    ],
  );

  Widget _row({
    required Key key,
    required Widget leading,
    required String title,
    String subtitle = '',
    Widget? trailing,
    VoidCallback? onTap,
  }) => ListTile(
    key: key,
    onTap: onTap,
    leading: leading,
    title: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
    ),
    subtitle: subtitle.isEmpty
        ? null
        : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: trailing,
  );

  Widget _pill(String text, VoidCallback onTap, {Key? key}) => FilledButton(
    key: key,
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: socoBlue,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: const TextStyle(
        fontFamily: kSovoFontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w800,
      ),
    ),
    child: Text(text),
  );

  Widget _contactRow(Json c) {
    final room = c['conversation'];
    final isGroup = room is Map && room['type'] == 'group';
    return _row(
      key: ValueKey('search-contact-${c['id']}'),
      leading: UserAvatar(
        name: '${c['name']}',
        username: c['username'] as String?,
        size: 40,
        group: isGroup,
        circular: true,
        fetchProfileImage: !widget.api.isDemo,
      ),
      title: '${c['name']}',
      subtitle: isGroup ? '${room['memberCount'] ?? ''}' : '@${c['username']}',
      onTap: room is Map<String, dynamic>
          ? () => _openRoom(room)
          : () => _message(c),
    );
  }

  Widget _messageRow(Json m) {
    final room = object(m['conversation']);
    final file = '${m['fileName'] ?? ''}';
    return _row(
      key: ValueKey('search-message-${m['id']}-${m['attachmentId'] ?? 0}'),
      leading: UserAvatar(
        name: '${room['name'] ?? m['sender']}',
        size: 40,
        group: room['type'] == 'group',
        circular: true,
        fetchProfileImage: false,
      ),
      title: '${room['name'] ?? m['sender']}',
      subtitle: file.isNotEmpty ? file : '${m['sender']}: ${m['text']}',
      onTap: () => _openRoom(room),
    );
  }

  Widget _personRow(Json p) => _row(
    key: ValueKey('search-person-${p['id']}'),
    leading: UserAvatar(
      name: '${p['displayName']}',
      username: '${p['username']}',
      size: 40,
      circular: true,
      online: p['online'] == true,
      fetchProfileImage: !widget.api.isDemo,
    ),
    title: '${p['displayName']}',
    subtitle: '@${p['username']}',
    trailing: _pill(tr(context, 'search.message'), () => _message(p)),
  );

  Widget _postRow(FeedPost p) => _row(
    key: ValueKey('search-post-${p.id}'),
    leading: const AppIcon(LucideIcons.newspaper, color: socoBlue),
    title: postPreviewText(p.content).replaceAll('\n', ' '),
    subtitle: '${p.authorDisplayName ?? p.author} · ${p.likes}',
    onTap: () {
      Navigator.of(context).pop();
      widget.onOpenFeedPost(p.id);
    },
  );

  Widget _productRow(Json p) {
    final id = p['id'];
    final amount = p['priceAmount'];
    final price = amount is num
        ? formatMarketPrice(amount.toInt(), '${p['priceUnit'] ?? 'VND'}')
        : '';
    return _row(
      key: ValueKey('search-product-$id'),
      onTap: id is int && id > 0
          ? () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => MarketProductDetailScreen.readOnly(
                  api: widget.api,
                  product: p,
                ),
              ),
            )
          : null,
      leading: const AppIcon(LucideIcons.store, color: socoViolet),
      title: '${p['title']}',
      subtitle: [
        price,
        '${p['sellerName'] ?? ''}',
      ].where((e) => e.isNotEmpty).join(' · '),
    );
  }
}
