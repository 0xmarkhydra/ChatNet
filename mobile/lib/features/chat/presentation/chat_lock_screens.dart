import 'dart:async';

import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../presentation/conversation_avatar.dart';
import '../data/chat_lock_store.dart';

/// CH-01h & CH-01i: 6-digit PIN setup / unlock gate with temporary lockout.
class ChatLockPinScreen extends StatefulWidget {
  const ChatLockPinScreen({
    super.key,
    required this.store,
    this.setupMode = false,
  });

  final ChatLockStore store;
  final bool setupMode;

  @override
  State<ChatLockPinScreen> createState() => _ChatLockPinScreenState();
}

class _ChatLockPinScreenState extends State<ChatLockPinScreen> {
  String _pin = '';
  String? _firstPin;
  String? _errorKey;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void dispose() {
    _countdown?.cancel();
    super.dispose();
  }

  void _syncTimer() {
    _countdown?.cancel();
    if (!widget.store.state.value.isTemporarilyLocked()) return;
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (!widget.store.state.value.isTemporarilyLocked()) {
        _countdown?.cancel();
      }
      setState(() {});
    });
  }

  Future<void> _onDigit(String digit) async {
    if (_pin.length >= ChatLockStore.pinLength) return;
    if (!widget.setupMode && widget.store.state.value.isTemporarilyLocked()) {
      return;
    }
    setState(() {
      _errorKey = null;
      _pin += digit;
    });
    if (_pin.length < ChatLockStore.pinLength) return;
    final entered = _pin;
    if (widget.setupMode) {
      if (_firstPin == null) {
        setState(() {
          _firstPin = entered;
          _pin = '';
        });
        return;
      }
      if (_firstPin != entered) {
        setState(() {
          _firstPin = null;
          _pin = '';
          _errorKey = 'chatLock.pinMismatch';
        });
        return;
      }
      await widget.store.setPin(entered);
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    final result = await widget.store.unlock(entered);
    if (!mounted) return;
    if (result == PinCheckResult.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _pin = '';
      _errorKey = result == PinCheckResult.lockedOut
          ? 'chatLock.lockedOut'
          : 'chatLock.wrongPin';
    });
    if (result == PinCheckResult.lockedOut) _syncTimer();
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'chatLock.resetTitle')),
        content: Text(tr(dialogContext, 'chatLock.resetBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'chatLock.resetConfirm')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.store.resetAll();
      if (mounted) Navigator.of(context).pop(false);
    }
  }

  Widget _keypadButton(String label, {VoidCallback? onTap, Widget? child}) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      height: 60,
      child: Material(
        color: colors.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('pin-key-$label'),
          onTap: onTap,
          child: Center(
            child:
                child ??
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? colors.secondary : colors.primary;
    final lockedSecs = widget.setupMode
        ? 0
        : widget.store.state.value.remainingLockSeconds();
    final tempLocked = lockedSecs > 0;
    final titleKey = widget.setupMode
        ? (_firstPin == null ? 'chatLock.setupTitle' : 'chatLock.confirmTitle')
        : 'chatLock.unlockTitle';
    final errorText = tempLocked
        ? tr(context, 'chatLock.lockedOut').replaceAll('{secs}', '$lockedSecs')
        : (_errorKey != null ? tr(context, _errorKey!) : null);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space4,
                vertical: SocoTokens.space2,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.of(context).pop(false),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.surface,
                      foregroundColor: colors.onSurface,
                      minimumSize: const Size.square(SocoTokens.touch),
                      shape: const CircleBorder(),
                    ),
                    icon: const AppIcon(LucideIcons.x, size: 18),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SocoTokens.space3,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(
                        SocoTokens.radiusFull,
                      ),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          LucideIcons.shieldCheck,
                          size: 14,
                          color: accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tr(context, 'chatLock.localBadge'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(SocoTokens.space4),
                child: Column(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            accent.withValues(alpha: 0.18),
                            accent.withValues(alpha: 0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Center(
                        child: AppIcon(
                          tempLocked
                              ? LucideIcons.lockKeyhole
                              : LucideIcons.lock,
                          size: 32,
                          color: tempLocked ? colors.error : accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: SocoTokens.space4),
                    Text(
                      tr(context, titleKey),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: SocoTokens.space2),
                    Text(
                      tr(context, 'chatLock.subtitle'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: SocoTokens.space5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < ChatLockStore.pinLength; i++)
                          Container(
                            key: ValueKey('pin-dot-$i'),
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? (tempLocked ? colors.error : accent)
                                  : Colors.transparent,
                              border: Border.all(
                                color: tempLocked
                                    ? colors.error
                                    : (i < _pin.length
                                          ? accent
                                          : colors.outline),
                                width: 1.8,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: SocoTokens.space3),
                      Text(
                        errorText,
                        key: const ValueKey('pin-error-text'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: SocoTokens.label,
                          fontWeight: FontWeight.w600,
                          color: colors.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: SocoTokens.space5),
                    for (final row in const [
                      ['1', '2', '3'],
                      ['4', '5', '6'],
                      ['7', '8', '9'],
                    ]) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (final d in row)
                            _keypadButton(
                              d,
                              onTap: tempLocked ? null : () => _onDigit(d),
                            ),
                        ],
                      ),
                      const SizedBox(height: SocoTokens.space3),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        const SizedBox(width: 72, height: 60),
                        _keypadButton(
                          '0',
                          onTap: tempLocked ? null : () => _onDigit('0'),
                        ),
                        _keypadButton(
                          'back',
                          onTap: tempLocked ? null : _backspace,
                          child: AppIcon(
                            LucideIcons.delete,
                            size: 22,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                    if (!widget.setupMode) ...[
                      const SizedBox(height: SocoTokens.space4),
                      TextButton(
                        key: const ValueKey('pin-forgot-reset'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, SocoTokens.touch),
                        ),
                        onPressed: _confirmReset,
                        child: Text(tr(context, 'chatLock.forgotPin')),
                      ),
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

/// CH-01j: Vault listing all locked conversations once unlocked.
class LockedChatsScreen extends StatelessWidget {
  const LockedChatsScreen({
    super.key,
    required this.api,
    required this.store,
    required this.conversations,
    required this.onOpenRoom,
  });

  final Api api;
  final ChatLockStore store;
  final List<Json> conversations;
  final ValueChanged<Json> onOpenRoom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space2,
                vertical: SocoTokens.space1,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr(context, 'common.back'),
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
                    child: Text(
                      tr(context, 'chatLock.vaultTitle'),
                      style: TextStyle(
                        fontSize: SocoTokens.subtitle,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('chat-lock-now'),
                    tooltip: tr(context, 'chatLock.lockNow'),
                    onPressed: () {
                      store.lockNow();
                      Navigator.of(context).maybePop();
                    },
                    style: IconButton.styleFrom(
                      backgroundColor: dark
                          ? colors.surfaceContainer
                          : SocoTokens.accentSoft,
                      foregroundColor: dark ? colors.secondary : colors.primary,
                      minimumSize: const Size.square(SocoTokens.touch),
                      shape: const CircleBorder(),
                    ),
                    icon: const AppIcon(LucideIcons.lock, size: 18),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<ChatLockState>(
                valueListenable: store.state,
                builder: (context, lockState, _) {
                  final lockedRooms = conversations.where((room) {
                    final id = (room['id'] as num?)?.toInt();
                    return id != null && lockState.lockedRoomIds.contains(id);
                  }).toList();
                  if (lockedRooms.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(SocoTokens.space6),
                        child: Text(
                          tr(context, 'chatLock.empty'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(SocoTokens.space4),
                    itemCount: lockedRooms.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: SocoTokens.space2),
                    itemBuilder: (context, index) {
                      final room = lockedRooms[index];
                      final id = (room['id'] as num).toInt();
                      final name = room['name']?.toString() ?? '';
                      return Material(
                        key: ValueKey('locked-room-$id'),
                        color: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusLg,
                          ),
                          side: BorderSide(color: colors.outlineVariant),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: ConversationAvatarView(
                            room: room,
                            size: 42,
                            fetchProfileImage: !api.isDemo,
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: TextButton(
                            onPressed: () => store.toggleRoomLock(id, false),
                            child: Text(tr(context, 'chatLock.unlockRoom')),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            onOpenRoom(room);
                          },
                        ),
                      );
                    },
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
