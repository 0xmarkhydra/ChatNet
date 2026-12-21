import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/soco_skeleton.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';
import 'contact_card.dart';

/// Lets the user choose one accepted friend to share; resolves to that username.
/// Matches FigCraft CC-D2 (picker) and CC-D3 (Executive Pass preview & confirm).
Future<String?> pickContactCardUsername(BuildContext context, Api api) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ContactCardPicker(api: api),
    );

enum _CardFilter { all, recent, friends }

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
  bool showPhone = false;
  bool showQr = true;
  _CardFilter filter = _CardFilter.all;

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

  Json? _selectedFriend() {
    final target = selected;
    if (target == null) return null;
    for (final item in friends ?? const <Json>[]) {
      if (item['username']?.toString() == target) return item;
    }
    return null;
  }

  Widget _buildPreview(BuildContext context, String usernameToSend) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final friend = _selectedFriend();
    final phone = friend?['phone']?.toString() ?? '';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'story.create.preview'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr(context, 'contactCard.template'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SocoTokens.caption,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: SocoTokens.space4),
            Center(
              child: ContactCard(
                api: widget.api,
                username: usernameToSend,
                friend: false,
                showQr: showQr,
                showPhone: showPhone,
                phone: phone,
              ),
            ),
            const SizedBox(height: SocoTokens.space4),
            Material(
              color: colors.surfaceContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                side: BorderSide(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    key: const ValueKey('contact-card-toggle-phone'),
                    value: showPhone,
                    onChanged: (value) => setState(() => showPhone = value),
                    title: Text(
                      tr(context, 'contactCard.showPhone'),
                      style: const TextStyle(fontSize: SocoTokens.label),
                    ),
                  ),
                  Divider(height: 1, color: colors.outlineVariant),
                  SwitchListTile.adaptive(
                    key: const ValueKey('contact-card-toggle-qr'),
                    value: showQr,
                    onChanged: (value) => setState(() => showQr = value),
                    title: Text(
                      tr(context, 'contactCard.showQr'),
                      style: const TextStyle(fontSize: SocoTokens.label),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SocoTokens.space4),
            FilledButton(
              key: const ValueKey('contact-card-confirm-send'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                ),
              ),
              onPressed: () => Navigator.pop(context, usernameToSend),
              child: Text(tr(context, 'contactCard.sendExecutive')),
            ),
            const SizedBox(height: SocoTokens.space1),
            TextButton(
              key: const ValueKey('contact-card-change-recipient'),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(SocoTokens.touch),
              ),
              onPressed: () => setState(() => preview = false),
              child: Text(tr(context, 'contactCard.changeRecipient')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usernameToSend = selected;
    if (preview && usernameToSend != null) {
      return _buildPreview(context, usernameToSend);
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final allFriends = friends ?? const <Json>[];
    final needle = query.trim().toLowerCase();
    final filtered = allFriends.where((item) {
      final name = item['displayName']?.toString().toLowerCase() ?? '';
      final username = item['username']?.toString().toLowerCase() ?? '';
      return needle.isEmpty ||
          name.contains(needle) ||
          username.contains(needle);
    }).toList();
    final options = filter == _CardFilter.recent
        ? filtered.take(5).toList()
        : filtered;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space4 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.68,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'chat.contactCardSend'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                tr(context, 'contactCard.template'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: colors.onSurfaceVariant,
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
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in [
                      (
                        _CardFilter.all,
                        tr(
                          context,
                          'contactCard.filterAll',
                        ).replaceAll('{count}', '${allFriends.length}'),
                      ),
                      (
                        _CardFilter.recent,
                        tr(context, 'contactCard.filterRecent'),
                      ),
                      (
                        _CardFilter.friends,
                        tr(context, 'contactCard.filterFriends'),
                      ),
                    ]) ...[
                      ChoiceChip(
                        key: ValueKey('contact-card-filter-${entry.$1.name}'),
                        label: Text(entry.$2),
                        selected: filter == entry.$1,
                        onSelected: (_) => setState(() => filter = entry.$1),
                      ),
                      const SizedBox(width: SocoTokens.space2),
                    ],
                  ],
                ),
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
                    ? const SocoInboxSkeletonList(count: 4)
                    : options.isEmpty
                    ? Center(
                        child: Text(
                          tr(context, 'chat.contactCardEmpty'),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: options.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: SocoTokens.space2),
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
                          final isSelected = username == selected;
                          final accent = dark
                              ? colors.secondary
                              : colors.primary;
                          return Material(
                            color: isSelected
                                ? (dark
                                      ? colors.surfaceContainer
                                      : SocoTokens.accentSoft)
                                : Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusMd,
                              ),
                              side: BorderSide(
                                color: isSelected
                                    ? accent
                                    : colors.outlineVariant,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              key: ValueKey('contact-card-option-$username'),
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
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text('@$username'),
                              selected: isSelected,
                              trailing: Checkbox(
                                value: isSelected,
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
                                      () => selected = isSelected
                                          ? null
                                          : username,
                                    ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: SocoTokens.space2),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('contact-card-preview'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    ),
                  ),
                  onPressed: selected == null
                      ? null
                      : () {
                          FocusScope.of(context).unfocus();
                          setState(() => preview = true);
                        },
                  child: Text(
                    tr(
                      context,
                      'contactCard.previewCta',
                    ).replaceAll('{count}', selected == null ? '0' : '1'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
