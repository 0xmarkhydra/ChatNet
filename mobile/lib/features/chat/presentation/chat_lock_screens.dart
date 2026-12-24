import 'dart:async';

import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../localization.dart';
import '../../../presentation/conversation_avatar.dart';
import '../data/chat_lock_store.dart';
import '../../../core/theme/sovo_hues.dart';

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

/// Readable red on the night scene.
const _pinError = SovoHues.lockError;

/// Smaller keys keep the whole pad visible on short phones.
double _keySize(BuildContext context) =>
    MediaQuery.sizeOf(context).height < 700 ? 56 : 72;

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
      if (widget.store.api.isDemo) {
        await widget.store.setPin(entered);
      } else if (!await _withPassword(
        title: 'chatLock.setupTitle',
        body: 'chatx.pinNeedsPassword',
        confirm: 'chatx.pinSave',
        action: (password) => widget.store.setPin(entered, password: password),
      )) {
        if (mounted) {
          setState(() {
            _firstPin = null;
            _pin = '';
          });
        }
        return;
      }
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
      _errorKey = switch (result) {
        PinCheckResult.lockedOut => 'chatLock.lockedOut',
        PinCheckResult.failed => 'groupAdmin.loadFailed',
        _ => 'chatLock.wrongPin',
      };
    });
    if (result == PinCheckResult.lockedOut) _syncTimer();
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  /// Runs [action] with the account password. True once the server took it.
  Future<bool> _withPassword({
    required String title,
    required String body,
    required String confirm,
    required Future<void> Function(String password) action,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PasswordDialog(
          title: title,
          body: body,
          confirm: confirm,
          action: action,
        ),
      ) ??
      false;

  Future<void> _confirmReset() async {
    if (!widget.store.api.isDemo) {
      final done = await _withPassword(
        title: 'chatLock.resetTitle',
        body: 'chatLock.resetBody',
        confirm: 'chatLock.resetConfirm',
        action: (password) => widget.store.resetAll(password: password),
      );
      if (done && mounted) Navigator.of(context).pop(false);
      return;
    }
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
    return SizedBox.square(
      dimension: _keySize(context),
      child: Material(
        color: SovoHues.whiteA33,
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
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: SkyColors.ink,
                  ),
                ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
      backgroundColor: SovoHues.nightScrim,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const SkyBackdrop(scene: SkyScene.chat, waveHeight: 0),
          const ColoredBox(color: SovoHues.nightScrimA66),
          SafeArea(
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
                        style: skyBarButtonStyle,
                        icon: const AppIcon(LucideIcons.x),
                      ),
                      const Spacer(),
                      Flexible(
                        child: GlassPill(
                          tr(
                            context,
                            widget.store.api.isDemo
                                ? 'chatLock.localBadge'
                                : 'chatx.lockBadge',
                          ),
                          icon: LucideIcons.shieldCheck,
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
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: SovoHues.whiteA33,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: errorText == null
                                  ? SkyColors.glassLine
                                  : _pinError,
                            ),
                          ),
                          child: Center(
                            child: AppIcon(
                              tempLocked ? LucideIcons.timer : LucideIcons.lock,
                              size: 28,
                              color: SkyColors.ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: SocoTokens.space4),
                        Text(
                          tr(context, titleKey),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: SkyColors.ink,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: SocoTokens.space2),
                        Text(
                          tr(context, 'chatLock.subtitle'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: SocoTokens.label,
                            color: SkyColors.inkSoft,
                          ),
                        ),
                        const SizedBox(height: SocoTokens.space5),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < ChatLockStore.pinLength; i++)
                              Container(
                                key: ValueKey('pin-dot-$i'),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: errorText != null
                                      ? _pinError
                                      : i < _pin.length
                                      ? SkyColors.ink
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: errorText != null
                                        ? _pinError
                                        : SkyColors.ink,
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
                            style: const TextStyle(
                              fontSize: SocoTokens.label,
                              fontWeight: FontWeight.w600,
                              color: _pinError,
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
                            SizedBox.square(dimension: _keySize(context)),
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
                                color: SkyColors.ink,
                              ),
                            ),
                          ],
                        ),
                        if (!widget.setupMode) ...[
                          const SizedBox(height: SocoTokens.space4),
                          TextButton(
                            key: const ValueKey('pin-forgot-reset'),
                            style: TextButton.styleFrom(
                              foregroundColor: SkyColors.ink,
                              minimumSize: const Size(44, SocoTokens.touch),
                            ),
                            onPressed: _confirmReset,
                            child: Text(
                              tr(
                                context,
                                widget.store.api.isDemo
                                    ? 'chatLock.forgotPin'
                                    : 'chatx.forgotPin',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for the account password and stays open until [action] succeeds.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    required this.body,
    required this.confirm,
    required this.action,
  });

  final String title, body, confirm;
  final Future<void> Function(String password) action;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final input = TextEditingController();
  bool busy = false;
  String? errorKey;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy || input.text.isEmpty) return;
    setState(() {
      busy = true;
      errorKey = null;
    });
    try {
      await widget.action(input.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final status = error is ApiError ? error.status : null;
      setState(() {
        busy = false;
        errorKey = switch (status) {
          403 => 'chatx.wrongPassword',
          429 => 'chatx.tooManyTries',
          _ => 'groupAdmin.loadFailed',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, widget.title)),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(context, widget.body)),
          const SizedBox(height: SocoTokens.space3),
          TextField(
            key: const ValueKey('chat-lock-password'),
            controller: input,
            enabled: !busy,
            autofocus: true,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: tr(context, 'account.currentPassword'),
              errorText: errorKey == null ? null : tr(context, errorKey!),
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context, false),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        key: const ValueKey('chat-lock-password-confirm'),
        onPressed: busy ? null : _submit,
        child: Text(tr(context, widget.confirm)),
      ),
    ],
  );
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
    final messenger = ScaffoldMessenger.of(context);
    final failed = SnackBar(content: Text(tr(context, 'chatx.lockFailed')));
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: SkyAppBar(
        title: tr(context, 'chatLock.vaultTitle'),
        actions: [
          IconButton(
            key: const ValueKey('chat-lock-now'),
            tooltip: tr(context, 'chatLock.lockNow'),
            onPressed: () {
              unawaited(
                store.lockNow().catchError((Object _) {
                  messenger.showSnackBar(failed);
                }),
              );
              Navigator.of(context).maybePop();
            },
            icon: const AppIcon(LucideIcons.lock),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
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
                            onPressed: () => store
                                .toggleRoomLock(id, false)
                                .catchError((Object _) {
                                  messenger.showSnackBar(failed);
                                }),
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
