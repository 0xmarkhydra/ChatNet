import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import 'contact_card.dart';
import '../../../../widgets.dart';

/// Lets the user choose one accepted friend to share; resolves to that username.
Future<String?> pickContactCardUsername(BuildContext context, Api api) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ContactCardPicker(api: api),
    );

class _ContactCardPicker extends StatefulWidget {
  const _ContactCardPicker({required this.api});

  final Api api;

  @override
  State<_ContactCardPicker> createState() => _ContactCardPickerState();
}

class _ContactCardPickerState extends State<_ContactCardPicker> {
  List<Json>? friends;
  bool failed = false;
  String query = '';
  String? selected;
  bool preview = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => failed = false);
    try {
      final all = objects(await widget.api.request('GET', '/api/friends'));
      if (!mounted) return;
      setState(
        () => friends = all
            .where(
              (item) =>
                  item['status'] == 'accepted' &&
                  item['blockedByMe'] != true &&
                  item['blockedByOther'] != true,
            )
            .toList(),
      );
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usernameToSend = selected;
    final colors = Theme.of(context).colorScheme;
    if (preview && usernameToSend != null) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(context, 'story.create.preview'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              ContactCard(
                api: widget.api,
                username: usernameToSend,
                friend: true,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                  ),
                  onPressed: () => Navigator.pop(context, usernameToSend),
                  child: Text(tr(context, 'chat.contactCardSend')),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: () => setState(() => preview = false),
                child: Text(tr(context, 'common.back')),
              ),
            ],
          ),
        ),
      );
    }
    final needle = query.trim().toLowerCase();
    final options = (friends ?? const <Json>[]).where((item) {
      final name = item['displayName']?.toString().toLowerCase() ?? '';
      final username = item['username']?.toString().toLowerCase() ?? '';
      return needle.isEmpty ||
          name.contains(needle) ||
          username.contains(needle);
    }).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space4 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'chat.contactCardSend'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              TextField(
                key: const ValueKey('contact-card-search'),
                autofocus: false,
                decoration: InputDecoration(
                  hintText: tr(context, 'chat.contactCardSearch'),
                  prefixIcon: const AppIcon(LucideIcons.search, size: 18),
                ),
                onChanged: (value) => setState(() => query = value),
              ),
              const SizedBox(height: SocoTokens.space2),
              Expanded(
                child: failed
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(tr(context, 'chat.contactCardLoadError')),
                            TextButton(
                              onPressed: _load,
                              child: Text(tr(context, 'common.retry')),
                            ),
                          ],
                        ),
                      )
                    : friends == null
                    ? const Center(child: CircularProgressIndicator())
                    : options.isEmpty
                    ? Center(
                        child: Text(
                          tr(context, 'chat.contactCardEmpty'),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final item = options[index];
                          final username = item['username']?.toString() ?? '';
                          final name =
                              item['displayName']
                                      ?.toString()
                                      .trim()
                                      .isNotEmpty ==
                                  true
                              ? item['displayName'].toString()
                              : username;
                          return ListTile(
                            key: ValueKey('contact-card-option-$username'),
                            contentPadding: EdgeInsets.zero,
                            leading: UserAvatar(
                              name: name,
                              username: username,
                              size: 40,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('@$username'),
                            selected: username == selected,
                            trailing: Checkbox(
                              value: username == selected,
                              onChanged: username.isEmpty
                                  ? null
                                  : (value) => setState(
                                      () => selected = value == true
                                          ? username
                                          : null,
                                    ),
                            ),
                            onTap: username.isEmpty
                                ? null
                                : () => setState(
                                    () => selected = selected == username
                                        ? null
                                        : username,
                                  ),
                          );
                        },
                      ),
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('contact-card-preview'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                  ),
                  onPressed: selected == null
                      ? null
                      : () {
                          FocusScope.of(context).unfocus();
                          setState(() => preview = true);
                        },
                  child: Text(tr(context, 'story.create.preview')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
