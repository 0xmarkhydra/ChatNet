import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/soco_skeleton.dart';
import '../../../localization.dart';
import '../../../widgets.dart';

/// MSG-007: invite links and pending join requests for one group, on the
/// existing `/api/conversations/{id}/invites` and `/join-requests` APIs.
/// The server checks every permission; this screen only reflects a 403.
class GroupInvitesScreen extends StatefulWidget {
  const GroupInvitesScreen({
    super.key,
    required this.api,
    required this.conversationId,
  });

  final Api api;
  final int conversationId;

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
    setState(() => createdUrl = groupInviteUri(token).toString());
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

  Widget _notice(_Section section, String emptyKey, bool empty) {
    final key = denied.contains(section)
        ? 'group.invites.noPermission'
        : failed.contains(section)
        ? 'group.invites.loadFailed'
        : empty
        ? emptyKey
        : null;
    if (key == null) return const SizedBox.shrink();
    if (key == 'group.invites.noPermission') {
      // UP-06: a 403 shows a warm notice card instead of a bare line.
      final dark = Theme.of(context).brightness == Brightness.dark;
      return Container(
        key: ValueKey('group-invites-denied-${section.name}'),
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: dark ? const Color(0x339A3412) : const Color(0xFFFFF6ED),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(
              LucideIcons.shieldAlert,
              size: 18,
              color: dark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                t(key),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: dark
                      ? const Color(0xFFFED7AA)
                      : const Color(0xFF9A3412),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(t(key), style: Theme.of(context).textTheme.bodyMedium),
    );
  }

  static final _touch = ButtonStyle(
    minimumSize: WidgetStateProperty.all(const Size(44, 44)),
  );

  Widget _heading(String key) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Text(t(key), style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _createCard() {
    final url = createdUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t('group.invites.expiry')),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          segments: [
            ButtonSegment(value: 24, label: Text(t('group.invites.expiry1d'))),
            ButtonSegment(value: 168, label: Text(t('group.invites.expiry7d'))),
          ],
          selected: {expiryHours},
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(minimumSize: const Size(0, 44)),
          onSelectionChanged: busy
              ? null
              : (value) => setState(() => expiryHours = value.single),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('group-invite-create'),
          style: _touch,
          onPressed: busy ? null : _create,
          icon: const AppIcon(LucideIcons.link, size: 18),
          label: Text(t('group.invites.create')),
        ),
        if (url != null) ...[
          const SizedBox(height: 10),
          Text(t('group.invites.created')),
          const SizedBox(height: 4),
          SelectableText(
            url,
            key: const ValueKey('group-invite-created-url'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                style: _touch,
                key: const ValueKey('group-invite-copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (mounted) _say(t('group.invites.copied'));
                },
                icon: const AppIcon(LucideIcons.copy, size: 16),
                label: Text(t('group.invites.copy')),
              ),
              TextButton.icon(
                style: _touch,
                onPressed: () => _share(url),
                icon: const AppIcon(LucideIcons.share2, size: 16),
                label: Text(t('group.invites.share')),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _linkRow(Json link, DateTime now) {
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
    return ListTile(
      key: ValueKey('group-invite-link-${link['id']}'),
      contentPadding: EdgeInsets.zero,
      leading: const AppIcon(LucideIcons.link),
      title: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            key: ValueKey('group-invite-status-${link['id']}'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: active ? const Color(0xFFDCFCE7) : const Color(0xFFF1F4F9),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: active
                    ? const Color(0xFF14803D)
                    : const Color(0xFF52627E),
              ),
            ),
          ),
          Text(uses, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      subtitle: Text(displayDateTime(link['expiresAt'])),
      trailing: active
          ? TextButton(
              key: ValueKey('group-invite-revoke-${link['id']}'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: const Color(0xFFE11C48),
              ),
              onPressed: busy ? null : () => _revoke(link),
              child: Text(t('group.invites.revoke')),
            )
          : null,
    );
  }

  Widget _requestRow(Json request) {
    final name = request['displayName']?.toString().trim();
    final username = request['username']?.toString() ?? '';
    final avatar = UserAvatar(
      name: name?.isNotEmpty == true ? name! : username,
      username: username,
      size: 40,
    );
    final title = Text(name?.isNotEmpty == true ? name! : username);
    final subtitle = Text('@$username');
    final actions = Wrap(
      spacing: 4,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [
        TextButton(
          key: ValueKey('group-join-reject-${request['id']}'),
          style: _touch,
          onPressed: busy ? null : () => _review(request, false),
          child: Text(t('group.invites.reject')),
        ),
        FilledButton(
          key: ValueKey('group-join-approve-${request['id']}'),
          style: _touch,
          onPressed: busy ? null : () => _review(request, true),
          child: Text(t('group.invites.approve')),
        ),
      ],
    );
    return LayoutBuilder(
      key: ValueKey('group-join-request-${request['id']}'),
      builder: (context, constraints) {
        final needsRoom =
            constraints.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        if (!needsRoom) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: avatar,
            title: title,
            subtitle: subtitle,
            trailing: actions,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: avatar,
              title: title,
              subtitle: subtitle,
            ),
            Align(alignment: AlignmentDirectional.centerEnd, child: actions),
          ],
        );
      },
    );
  }

  AppBar _header() {
    final title = t('group.invites.title');
    final theme = Theme.of(context);
    final viewport =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final leadingWidth = Navigator.canPop(context) ? kToolbarHeight : 0.0;
    const titleSpacing = NavigationToolbar.kMiddleSpacing;
    final available = viewport - leadingWidth - 2 * titleSpacing;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: available > 0 ? available : 1);
    final needed = painter.height.ceilToDouble() + 16;
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return AppBar(
      titleSpacing: titleSpacing,
      toolbarHeight: needed > kToolbarHeight ? needed : kToolbarHeight,
      title: Text(title, softWrap: true, maxLines: lines > 0 ? lines : 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: _header(),
      body: loading
          ? SocoSkeleton.list(key: const ValueKey('group-invites-loading'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: const ValueKey('group-invites-list'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  _heading('group.invites.linksHeading'),
                  if (!denied.contains(_Section.links)) _createCard(),
                  _notice(
                    _Section.links,
                    'group.invites.noLinks',
                    links.isEmpty,
                  ),
                  for (final link in links) _linkRow(link, now),
                  _heading('group.invites.requestsHeading'),
                  _notice(
                    _Section.requests,
                    'group.invites.noRequests',
                    requests.isEmpty,
                  ),
                  for (final request in requests) _requestRow(request),
                ],
              ),
            ),
    );
  }
}
