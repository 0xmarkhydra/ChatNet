import 'package:soco/core/widgets/app_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';

import 'api.dart';
import 'auth_copy.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'features/settings/presentation/account_recovery_screens.dart';
import 'localization.dart' show UiTranslations;
import 'widgets.dart' show SocoLogo;
import 'package:flutter/services.dart';

part 'features/auth/presentation/auth_screen/auth_screen_actions.dart';
part 'features/auth/presentation/auth_screen/auth_screen_chooser.dart';
part 'features/auth/presentation/auth_screen/auth_screen_form.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onDemo,
    this.reauthenticationRequired = false,
  });

  final Api api;
  final VoidCallback onAuthenticated;
  final VoidCallback onDemo;
  final bool reauthenticationRequired;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  final emailController = TextEditingController();
  final otpController = TextEditingController();
  final passwordController = TextEditingController();
  final emailFocus = FocusNode();
  final passwordFocus = FocusNode();
  final otpFocus = FocusNode();
  final nameController = TextEditingController();
  final usernameController = TextEditingController();
  final regPasswordController = TextEditingController();
  final nameFocus = FocusNode();
  final usernameFocus = FocusNode();
  final regPasswordFocus = FocusNode();
  bool registering = false;
  bool chooser = true;
  bool passwordLogin = true;
  bool showPassword = false;
  String? verificationToken;
  String maskedEmail = '';
  int secondsLeft = 0;
  bool busy = false;
  String error = '';
  Timer? timer;
  String locale = 'vi';
  bool rememberEmail = false;
  bool preferenceTouched = false;
  bool localeTouched = false;

  @override
  void initState() {
    super.initState();
    final device =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    if (authLanguages.containsKey(device)) locale = device;
    _restorePreferences();
  }

  @override
  void dispose() {
    timer?.cancel();
    emailController.dispose();
    otpController.dispose();
    passwordController.dispose();
    emailFocus.dispose();
    passwordFocus.dispose();
    otpFocus.dispose();
    nameController.dispose();
    usernameController.dispose();
    regPasswordController.dispose();
    nameFocus.dispose();
    usernameFocus.dispose();
    regPasswordFocus.dispose();
    super.dispose();
  }

  bool expanded = false;

  DateTime _toggledAt = DateTime(2000);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final tablet = media.size.width >= 768;
    final keyboard = media.viewInsets.bottom > 0;
    final open = expanded || keyboard;
    return Scaffold(
      backgroundColor: context.sovo.bg,
      body: LayoutBuilder(
        builder: (context, box) {
          final h = box.maxHeight;
          final compactTop = media.padding.top + 84;
          final restTop = h < (compactTop + 96) * 2
              ? compactTop
              : (tablet ? 260.0 : h * .3)
                    .clamp(compactTop + 96, h * .5)
                    .toDouble();
          return TweenAnimationBuilder<double>(
            tween: Tween(end: open ? compactTop : restTop),
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            builder: (context, cardTop, _) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: cardTop + 12,
                  child: const SkyBackdrop(scene: SkyScene.chat),
                ),
                Positioned(
                  top: media.padding.top + 14,
                  left: 24,
                  right: 24,
                  child: Row(
                    children: [
                      const SizedBox.square(
                        dimension: 46,
                        child: _AuthBrandIcon(),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Sovo',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.5,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                if (cardTop > media.padding.top + 120)
                  Positioned(
                    left: 24,
                    right: 24,
                    top: media.padding.top + 76,
                    bottom: h - cardTop + 44,
                    child: Opacity(
                      opacity:
                          ((cardTop - compactTop) /
                                  (restTop - compactTop).clamp(1, 9999))
                              .clamp(0.0, 1.0),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.bottomStart,
                        child: SizedBox(
                          width: box.maxWidth - 48,
                          child: Text(
                            tr('brandSubtitle'),
                            style: const TextStyle(
                              fontSize: 26,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.4,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  key: const ValueKey('auth-card'),
                  top: cardTop,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: tablet ? 560 : 520),
                      child: Material(
                        type: MaterialType.transparency,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _onCardScroll,
                          child: CustomScrollView(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: ClampingScrollPhysics(),
                            ),
                            slivers: [
                              if (widget.reauthenticationRequired)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      20,
                                      0,
                                    ),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: message(
                                        tr('sessionRevoked'),
                                        alert: true,
                                      ),
                                    ),
                                  ),
                                ),
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    tablet ? 36 : 20,
                                    tablet ? 28 : 22,
                                    tablet ? 36 : 20,
                                    0,
                                  ),
                                  child: AnimatedSize(
                                    duration: const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                    alignment: Alignment.topCenter,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 320,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      layoutBuilder: (current, previous) =>
                                          Stack(
                                            alignment: Alignment.topCenter,
                                            children: [...previous, ?current],
                                          ),
                                      transitionBuilder: (child, animation) =>
                                          FadeTransition(
                                            opacity: animation,
                                            child: SlideTransition(
                                              position: Tween(
                                                begin: const Offset(0, .18),
                                                end: Offset.zero,
                                              ).animate(animation),
                                              child: child,
                                            ),
                                          ),
                                      child: KeyedSubtree(
                                        key: ValueKey(
                                          '${verificationToken != null}-$registering-$chooser-$passwordLogin',
                                        ),
                                        child: verificationToken == null
                                            ? form()
                                            : verification(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: _footer(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

const inputHeight = 60.0;

const passwordToggleSize = 44.0;

final _usernamePattern = RegExp(r'^[a-z0-9][a-z0-9_.-]{1,30}[a-z0-9]$');

// Brand mark: the same SVG the web app ships (assets/soco-mark.svg).
class _AuthBrandIcon extends StatelessWidget {
  const _AuthBrandIcon();
  @override
  Widget build(BuildContext context) => const SocoLogo(size: 46);
}

class _GoogleAuthIcon extends CustomPainter {
  const _GoogleAuthIcon();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    void draw(Path p, int color) =>
        canvas.drawPath(p, Paint()..color = Color(color));
    draw(
      Path()
        ..moveTo(22.56, 12.25)
        ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
        ..lineTo(12, 10)
        ..relativeLineTo(0, 4.26)
        ..relativeLineTo(5.92, 0)
        ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
        ..relativeLineTo(0, 2.77)
        ..relativeLineTo(3.57, 0)
        ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.09)
        ..close(),
      0xff4285f4,
    );
    draw(
      Path()
        ..moveTo(12, 23)
        ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.66)
        ..relativeLineTo(-3.57, -2.77)
        ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
        ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
        ..lineTo(2.18, 14.1)
        ..relativeLineTo(0, 2.84)
        ..cubicTo(3.99, 20.53, 7.7, 23, 12, 23)
        ..close(),
      0xff34a853,
    );
    draw(
      Path()
        ..moveTo(5.84, 14.09)
        ..relativeCubicTo(-.22, -.66, -.35, -1.36, -.35, -2.09)
        ..relativeCubicTo(0, -.73, .13, -1.43, .35, -2.09)
        ..lineTo(5.84, 7.06)
        ..lineTo(2.18, 7.06)
        ..cubicTo(1.43, 8.55, 1, 10.22, 1, 12)
        ..relativeCubicTo(0, 1.78, .43, 3.45, 1.18, 4.94)
        ..relativeLineTo(2.85, -2.22)
        ..relativeLineTo(.81, -.63)
        ..close(),
      0xfffbbc05,
    );
    draw(
      Path()
        ..moveTo(12, 5.38)
        ..relativeCubicTo(1.62, 0, 3.06, .56, 4.21, 1.64)
        ..relativeLineTo(3.15, -3.15)
        ..cubicTo(17.45, 2.09, 14.97, 1, 12, 1)
        ..cubicTo(7.7, 1, 3.99, 3.47, 2.18, 7.06)
        ..relativeLineTo(3.66, 2.84)
        ..relativeCubicTo(.87, -2.6, 3.3, -4.52, 6.16, -4.52)
        ..close(),
      0xffea4335,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoogleAuthIcon oldDelegate) => false;
}
