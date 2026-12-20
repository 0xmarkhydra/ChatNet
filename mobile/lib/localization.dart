import 'package:flutter/material.dart';

import 'core/i18n/control_messages.dart';
import 'core/i18n/fallback_messages.dart';
import 'core/i18n/screen_messages.dart';
import 'core/i18n/ui_source_messages.dart';

export 'core/i18n/ui_source_messages.dart';

const uiBundleVersion = '2026-12-09.story-reply';

class UiTranslations extends InheritedWidget {
  const UiTranslations({
    super.key,
    required this.messages,
    this.locale = 'vi',
    required super.child,
  });

  final Map<String, String> messages;
  final String locale;

  static String localeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiTranslations>()?.locale ??
      'vi';

  static String text(BuildContext context, String key) {
    final translations = context
        .dependOnInheritedWidgetOfExactType<UiTranslations>();
    return screenMessages[translations?.locale ?? 'vi']?[key] ??
        screenMessages['vi']?[key] ??
        localControlMessages[translations?.locale ?? 'vi']?[key] ??
        localControlMessages['vi']?[key] ??
        translations?.messages[key] ??
        feedComposeMessages[translations?.locale ?? 'vi']?[key] ??
        feedComposeMessages['vi']?[key] ??
        securityFallbackMessages[translations?.locale ?? 'vi']?[key] ??
        securityFallbackMessages['vi']?[key] ??
        uiSourceMessages[key] ??
        key;
  }

  @override
  bool updateShouldNotify(UiTranslations oldWidget) =>
      oldWidget.messages != messages || oldWidget.locale != locale;
}

String tr(BuildContext context, String key) =>
    UiTranslations.text(context, key);
