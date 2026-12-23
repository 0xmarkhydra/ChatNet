import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/soco_skeleton.dart';
import '../../../localization.dart';
import '../../../widgets.dart';

/// MSG-007 / FigCraft UP-06: invite links and pending join requests for one
/// group, on `/api/conversations/{id}/invites` and `/join-requests`.
/// The server checks every permission; this screen only reflects a 403.
class GroupInvitesScreen extends StatefulWidget {
  const GroupInvitesScreen({
    super.key,
    required this.api,
    required this.conversationId,
    this.groupName,
  });

  final Api api;
  final int conversationId;
  final String? groupName;

  @override
  State<GroupInvitesScreen> createState() => _GroupInvitesScreenState();
}

/// The web app opens an invite from the `groupInvite` query parameter.
Uri groupInviteUri(String token) =>
    Uri.parse(Api.siteUrl).replace(queryParameters: {'groupInvite': token});

/// Whether an invite link can still be used at [now].
bool groupInviteActive(Json link, DateTime now) {
  if (link['revokedAt'] != null) return false;
  final expires = DateTime.tryParse(link['expiresAt']?.toString() ?? '');
  if (expires == null || !now.isBefore(expires)) return false;
  final max = (link['maxUses'] as num?)?.toInt();
  final used = (link['useCount'] as num?)?.toInt() ?? 0;
  return max == null || used < max;
}

enum _Section { links, requests }

class _GroupInvitesScreenState extends State<GroupInvitesScreen> {
  List<Json> links = [];
  List<Json> requests = [];
  final denied = <_Section>{};
  final failed = <_Section>{};
  bool loading = true, busy = false;
  int expiryHours = 24;
  String? createdUrl;
  _Section activeTab = _Section.links;

  String t(String key) => tr(context, key);
  String get _base => '/api/conversations/${widget.conversationId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    await Future.wait([
      _fetch(_Section.links, '$_base/invites', (items) => links = items),
      _fetch(
        _Section.requests,
        '$_base/join-requests',
        (items) => requests = items,
      ),
    ]);
    if (mounted) setState(() => loading = false);
  }

  Future<void> _fetch(
    _Section section,
    String path,
    void Function(List<Json>) apply,
  ) async {
    try {
      final items = objects(await widget.api.request('GET', path));
      if (!mounted) return;
      setState(() {
        apply(items);
        denied.remove(section);
        failed.remove(section);
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => (e.status == 403 ? denied : failed).add(section));
    } catch (_) {
      if (mounted) setState(() => failed.add(section));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) _say(t('group.invites.actionFailed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _create() => _run(() async {
    final result = object(
      await widget.api.request('POST', '$_base/invites', {
        'expiresInHours': expiryHours,
        'maxUses': 0,
      }),
    );
    final token = result['token'];
    if (token is! String || token.isEmpty) throw const FormatException();
    setState(() {
      createdUrl = groupInviteUri(token).toString();
      activeTab = _Section.links;
    });
    await _fetch(_Section.links, '$_base/invites', (items) => links = items);
  });

  Future<void> _revoke(Json link) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(tr(dialogContext, 'group.invites.revokeConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'group.invites.cancel')),
          ),
          FilledButton(
            key: const ValueKey('group-invite-revoke-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'group.invites.revoke')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await widget.api.request('DELETE', '$_base/invites/${link['id']}');
      await _fetch(_Section.links, '$_base/invites', (items) => links = items);
    });
  }

  Future<void> _review(Json request, bool approve) => _run(() async {
    await widget.api.request('POST', '$_base/join-requests/${request['id']}', {
      'approve': approve,
    });
    if (mounted) setState(() => requests.remove(request));
  });

  Future<void> _share(String url) async {
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: url,
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) _say(t('group.invites.actionFailed'));
    }
  }

  Widget _header() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final subtitle = widget.groupName?.trim() ?? '';
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space1,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('group-invites-back'),
            tooltip: t('common.back'),
            onPressed: () => Navigator.of(context).maybePop(),
            style: IconButton.styleFrom(
              backgroundColor: dark
                  ? colors.surfaceContainer
                  : theme.scaffoldBackgroundColor,
              foregroundColor: colors.onSurface,
              minimumSize: const Size.square(SocoTokens.touch),
              shape: const CircleBorder(),
            ),
            icon: const AppIcon(LucideIcons.arrowLeft, size: 18),
          ),
          const SizedBox(width: SocoTokens.space2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('group.invites.title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.subtitle,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (!denied.contains(_Section.links))
            IconButton(
              key: const ValueKey('group-invite-header-create'),
              tooltip: t('group.invites.create'),
              onPressed: busy ? null : _create,
              style: IconButton.styleFrom(
                backgroundColor: dark
                    ? colors.surfaceContainer
                    : SocoTokens.accentSoft,
                foregroundColor: dark ? colors.secondary : colors.primary,
                minimumSize: const Size.square(SocoTokens.touch),
                shape: const CircleBorder(),
              ),
              icon: const AppIcon(LucideIcons.plus, size: 18),
            ),
        ],
      ),
    );
  }

  Widget _segmentedTabs() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    Widget tab(_Section section, String label, int count, Key key) {
      final selected = activeTab == section;
      final accent = dark ? colors.secondary : colors.primary;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => activeTab = section),
            child: Container(
              constraints: const BoxConstraints(minHeight: 38),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: selected ? colors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: selected
                    ? Border.all(color: colors.outlineVariant)
                    : null,
              ),
              child: Text(
                '$label ($count)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? accent : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? colors.surfaceContainer : SocoTokens.accentSoft,
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
      ),
      child: Row(
        children: [
          tab(
            _Section.links,
            t('group.invites.linksHeading'),
            links.length,
            const ValueKey('group-invites-tab-links'),
          ),
          const SizedBox(width: 4),
          tab(
            _Section.requests,
            t('group.invites.requestsHeading'),
            requests.length,
            const ValueKey('group-invites-tab-requests'),
          ),
        ],
      ),
    );
  }

  Widget _notice(_Section section, String emptyKey, bool empty) {
    final isDenied = denied.contains(section);
    final isFailed = failed.contains(section);
    final key = isDenied
        ? 'group.invites.noPermission'
        : isFailed
        ? 'group.invites.loadFailed'
        : empty
        ? emptyKey
        : null;
    if (key == null) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final bg = isDenied
        ? (dark ? const Color(0xFF431407) : const Color(0xFFFFF7ED))
        : colors.surface;
    final border = isDenied
        ? (dark ? const Color(0xFF9A3412) : const Color(0xFFFED7AA))
        : colors.outlineVariant;
    final fg = isDenied
        ? (dark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412))
        : colors.onSurfaceVariant;
    return Container(
      key: isDenied ? ValueKey('group-invites-denied-${section.name}') : null,
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        border: Border.all(color: border),
      ),
      child: Text(
        t(key),
        style: TextStyle(
          fontSize: SocoTokens.label,
          color: fg,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _createCard() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? colors.secondary : colors.primary;
    final url = createdUrl;

    Widget expiryChip(int hours, String key) {
      final selected = expiryHours == hours;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          onTap: busy ? null : () => setState(() => expiryHours = hours),
          child: Container(
            constraints: const BoxConstraints(minHeight: SocoTokens.touch),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected
                  ? (dark ? colors.surfaceContainer : SocoTokens.accentSoft)
                  : theme.scaffoldBackgroundColor,
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              border: Border.all(
                color: selected ? accent : colors.outlineVariant,
              ),
            ),
            child: Text(
              t(key),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : colors.onSurface,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('group.invites.expiry'),
            style: TextStyle(
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: SocoTokens.space2),
          Row(
            children: [
              expiryChip(24, 'group.invites.expiry1d'),
              const SizedBox(width: SocoTokens.space2),
              expiryChip(168, 'group.invites.expiry7d'),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          FilledButton.icon(
            key: const ValueKey('group-invite-create'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(SocoTokens.touch),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              ),
            ),
            onPressed: busy ? null : _create,
            icon: const AppIcon(LucideIcons.link, size: 18),
            label: Text(t('group.invites.create')),
          ),
          if (url != null) ...[
            const SizedBox(height: SocoTokens.space3),
            Text(
              t('group.invites.created'),
              style: TextStyle(
                fontSize: SocoTokens.caption,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            SelectableText(
              url,
              key: const ValueKey('group-invite-created-url'),
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: SocoTokens.space2),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('group-invite-copy'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(SocoTokens.touch),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusMd,
                        ),
                      ),
                    ),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (mounted) _say(t('group.invites.copied'));
                    },
                    icon: const AppIcon(LucideIcons.copy, size: 16),
                    label: Text(t('group.invites.copy')),
                  ),
                ),
                const SizedBox(width: SocoTokens.space2),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(SocoTokens.touch),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusMd,
                        ),
                      ),
                    ),
                    onPressed: () => _share(url),
                    icon: const AppIcon(LucideIcons.share2, size: 16),
                    label: Text(t('group.invites.share')),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _linkCard(Json link, DateTime now) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final active = groupInviteActive(link, now);
    final status = link['revokedAt'] != null
        ? t('group.invites.revoked')
        : active
        ? t('group.invites.active')
        : t('group.invites.expired');
    final max = (link['maxUses'] as num?)?.toInt();
    final uses = t('group.invites.uses')
        .replaceAll('{used}', '${(link['useCount'] as num?)?.toInt() ?? 0}')
        .replaceAll('{max}', max == null ? '∞' : '$max');
    final badgeBg = active
        ? (dark ? const Color(0xFF064E3B) : const Color(0xFFDCFCE7))
        : (dark ? colors.surfaceContainer : SocoTokens.surfaceInput);
    final badgeFg = active
        ? (dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))
        : colors.onSurfaceVariant;
    final revokeBg = dark ? const Color(0xFF4C0519) : const Color(0xFFFFF1F2);
    final revokeBorder = dark
        ? const Color(0xFF9F1239)
        : const Color(0xFFFECDD3);
    final revokeFg = dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
    return Container(
      key: ValueKey('group-invite-link-${link['id']}'),
      margin: const EdgeInsets.only(top: SocoTokens.space2),
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(
          color: active
              ? (dark ? colors.secondary : colors.primary)
              : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              Expanded(
                child: Text(
                  uses,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          Text(
            displayDateTime(link['expiresAt']),
            style: TextStyle(
              fontSize: SocoTokens.label,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          if (active) ...[
            const SizedBox(height: SocoTokens.space2),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                key: ValueKey('group-invite-revoke-${link['id']}'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: revokeBg,
                  foregroundColor: revokeFg,
                  side: BorderSide(color: revokeBorder),
                  minimumSize: const Size(88, SocoTokens.touch),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  ),
                ),
                onPressed: busy ? null : () => _revoke(link),
                child: Text(t('group.invites.revoke')),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _requestCard(Json request) {
    final colors = Theme.of(context).colorScheme;
    final name = request['displayName']?.toString().trim();
    final username = request['username']?.toString() ?? '';
    final display = name?.isNotEmpty == true ? name! : username;
    return Container(
      key: ValueKey('group-join-request-${request['id']}'),
      margin: const EdgeInsets.only(top: SocoTokens.space2),
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              UserAvatar(name: display, username: username, size: 40),
              const SizedBox(width: SocoTokens.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.body,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      '@$username',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space3),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: ValueKey('group-join-approve-${request['id']}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(SocoTokens.touch),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    ),
                  ),
                  onPressed: busy ? null : () => _review(request, true),
                  child: Text(t('group.invites.approve')),
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              Expanded(
                flex: 1,
                child: OutlinedButton(
                  key: ValueKey('group-join-reject-${request['id']}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(SocoTokens.touch),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    ),
                  ),
                  onPressed: busy ? null : () => _review(request, false),
                  child: Text(t('group.invites.reject')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: loading
                  ? const SocoInboxSkeletonList(count: 4)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        key: const ValueKey('group-invites-list'),
                        padding: const EdgeInsets.all(SocoTokens.space4),
                        children: [
                          _segmentedTabs(),
                          const SizedBox(height: SocoTokens.space3),
                          if (activeTab == _Section.links) ...[
                            if (!denied.contains(_Section.links)) _createCard(),
                            if (links.isEmpty ||
                                denied.contains(_Section.links) ||
                                failed.contains(_Section.links)) ...[
                              const SizedBox(height: SocoTokens.space3),
                              _notice(
                                _Section.links,
                                'group.invites.noLinks',
                                links.isEmpty,
                              ),
                            ],
                            for (final link in links) _linkCard(link, now),
                          ] else ...[
                            _notice(
                              _Section.requests,
                              'group.invites.noRequests',
                              requests.isEmpty,
                            ),
                            for (final request in requests)
                              _requestCard(request),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
