import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'core/theme/dark_mode.dart';
import 'core/theme/soco_accent_palette.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/theme/soco_density.dart';
import 'core/theme/soco_motion_preference.dart';
import 'core/theme/soco_shad_theme.dart';
import 'core/i18n/ui_bundle_loader.dart';

import 'state/app_providers.dart';

import 'api.dart';
import 'auth_screen.dart';
import 'demo.dart';
import 'home_shell.dart';
import 'feed_post_links.dart';
import 'features/discover/presentation/place_page.dart';
import 'features/feed/presentation/widgets/topic_links.dart';
import 'language_picker.dart';
import 'localization.dart';
import 'theme.dart';

class SocoApp extends StatefulWidget {
  const SocoApp({super.key, required this.api});

  final Api api;

  @override
  State<SocoApp> createState() => _SocoAppState();
}

class _SocoAppState extends State<SocoApp> {
  final _shell = GlobalKey<HomeShellState>();
  late Api api = widget.api;
  late final _motion = SocoMotionPreference(widget.api);
  Map<String, String> messages = uiSourceMessages;
  String uiLocale = 'vi';
  int localeRequest = 0;
  Api? _revocationSource;
  bool _reauthenticationRequired = false;

  @override
  void initState() {
    super.initState();
    _watchRevocations(api);
    unawaited(loadDarkMode(api));
    unawaited(loadDensity(api));
    unawaited(loadAccentPalette(api));
    unawaited(_motion.restore());
    if (api.session != null) unawaited(_loadLocale());
  }

  void _watchRevocations(Api next) {
    _revocationSource?.sessionRevocations.removeListener(_onSessionRevoked);
    _revocationSource = next;
    next.sessionRevocations.addListener(_onSessionRevoked);
  }

  void _onSessionRevoked() {
    final previous = api;
    if (!mounted || !identical(_revocationSource, previous)) return;
    final next = Api(storage: previous.storage);
    _watchRevocations(next);
    ++localeRequest;
    setState(() {
      api = next;
      messages = uiSourceMessages;
      _reauthenticationRequired = true;
      uiLocale = 'vi';
    });
    scheduleMicrotask(previous.dispose);
  }

  @override
  void dispose() {
    _revocationSource?.sessionRevocations.removeListener(_onSessionRevoked);
    _motion.dispose();
    super.dispose();
  }

  void _authenticated(Api next) {
    ++localeRequest;
    _watchRevocations(next);
    setState(() {
      api = next;
      messages = uiSourceMessages;
      _reauthenticationRequired = false;
      uiLocale = 'vi';
    });
    unawaited(_loadLocale());
  }

  String _effectiveLocale(String preference) {
    var code = preference.trim().toLowerCase().split('-').first;
    if (code == 'auto') {
      code = WidgetsBinding.instance.platformDispatcher.locale.languageCode
          .toLowerCase();
    }
    return languageCatalog.containsKey(code) ? code : 'vi';
  }

  static const _storedLocaleKey = 'app.locale';
  static String _storedBundleKey(String locale) =>
      'app.uiBundle.$locale.$uiBundleVersion';

  // Demo and QA preview data never touch device storage.
  Future<String?> _readStored(Api client, String key) async {
    if (client.isDemo) return null;
    try {
      return await client.storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeStored(Api client, String key, String value) async {
    if (client.isDemo) return;
    try {
      await client.storage.write(key: key, value: value);
    } catch (_) {}
  }

  Map<String, String>? _decodeBundle(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return null;
    }
  }

  /// Applies the last locale (and its translated bundle) saved on this
  /// device, so the app opens in the chosen language before, or without,
  /// a network round trip.
  Future<void> _restoreStoredLocale(
    Api client,
    bool Function() isCurrent,
  ) async {
    final stored = await _readStored(client, _storedLocaleKey);
    if (!isCurrent() ||
        stored == null ||
        stored == uiLocale ||
        !languageCatalog.containsKey(stored)) {
      return;
    }
    final bundle = stored == 'vi' || client.isDemo
        ? null
        : _decodeBundle(await _readStored(client, _storedBundleKey(stored)));
    if (!isCurrent()) return;
    setState(() {
      uiLocale = stored;
      messages = {
        ...uiSourceMessages,
        if (stored == 'en') ...demoEnglishBundle,
        ...?bundle,
      };
    });
  }

  Future<void> _loadLocale([String? preference]) async {
    final request = ++localeRequest;
    final client = api;
    final generation = client.generation;
    bool isCurrent() =>
        mounted &&
        request == localeRequest &&
        identical(api, client) &&
        generation == client.generation;

    try {
      if (preference == null) await _restoreStoredLocale(client, isCurrent);
      if (!isCurrent()) return;
      final prefs = preference == null
          ? object(await client.request('GET', '/api/preferences'))
          : null;
      if (!isCurrent()) return;
      var requested = preference ?? prefs?['appLocale']?.toString() ?? 'auto';
      if (preference == null && requested.trim().toLowerCase() == 'auto') {
        // Carry the language picked on the sign-in screen into the app
        // when the account has no explicit language yet.
        final signInLocale = await _readStored(client, 'auth.locale');
        if (!isCurrent()) return;
        if (signInLocale != null && languageCatalog.containsKey(signInLocale)) {
          requested = signInLocale;
        }
      }
      final locale = _effectiveLocale(requested);
      unawaited(_writeStored(client, _storedLocaleKey, locale));
      final fallback = <String, String>{
        ...uiSourceMessages,
        if (locale == 'en') ...demoEnglishBundle,
        if (locale == uiLocale) ...messages,
      };
      setState(() {
        messages = fallback;
        uiLocale = locale;
      });
      if (locale == 'vi' || client.isDemo) return;
      final result = await loadUiBundle(
        locale: locale,
        version: uiBundleVersion,
        source: uiSourceMessages,
        fallback: fallback,
        isCurrent: isCurrent,
        fetch: (payload) async =>
            object(await client.request('POST', '/api/i18n/bundle', payload)),
      );
      if (result == null || !isCurrent()) return;
      setState(() => messages = result.messages);
      if (result.failedBatches == 0) {
        unawaited(
          _writeStored(
            client,
            _storedBundleKey(locale),
            jsonEncode(result.messages),
          ),
        );
      }
      if (result.failedBatches > 0) {
        debugPrint(
          'UI localization: ${result.failedBatches} incomplete batches',
        );
      }
    } catch (_) {
      if (isCurrent()) debugPrint('UI localization could not be loaded');
    }
  }

  Future<void> _logout() async {
    final current = api;
    ++localeRequest;
    try {
      await current.logout();
    } finally {
      if (mounted && identical(api, current)) {
        ++localeRequest;
        setState(() {
          api = Api();
          _watchRevocations(api);
          _reauthenticationRequired = false;
          messages = uiSourceMessages;
          uiLocale = 'vi';
        });
      }
      current.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    MaterialApp materialApp(
      SocoAppearance appearance,
      SocoAccentPalette accent,
    ) {
      final mode = switch (appearance) {
        SocoAppearance.dark => ThemeMode.dark,
        SocoAppearance.system => ThemeMode.system,
        _ => ThemeMode.light,
      };
      return MaterialApp(
        title: 'Sovo',
        debugShowCheckedModeBanner: false,
        theme: buildSocoTheme(accent: accent),
        darkTheme: buildSocoDarkTheme(accent: accent),
        themeMode: mode,
        locale: Locale(uiLocale),
        supportedLocales: [
          for (final code in languageCatalog.keys) Locale(code),
        ],
        // Without GlobalWidgetsLocalizations the layout stays left to right, as
        // no screen has been designed for right-to-left languages yet.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => SocoMotionScope(
          preference: _motion,
          child: SocoMotionMedia(
            child: DarkModeScope(
              legacyFilter: false,
              child: kIsWeb && kDebugMode
                  ? child!
                  : ShadTheme(
                      data: socoShadTheme,
                      child: ShadAppBuilder(child: child),
                    ),
            ),
          ),
        ),
        onGenerateRoute: (settings) {
          final uri = Uri.tryParse(settings.name ?? '');
          final topic = uri == null ? null : topicFromSharedUri(uri);
          if (api.session == null) return null;
          final place = uri == null ? null : placeFromSharedUri(uri);
          if (place != null) {
            final route = MaterialPageRoute<int>(
              settings: settings,
              builder: (_) => PlacePage(api: api, initialId: place),
            );
            final account = api.user['id'];
            route.popped.then((id) {
              if (id != null && mounted && api.user['id'] == account) {
                _shell.currentState?.openFeedPost(id);
              }
            });
            return route;
          }
          if (topic == null) return null;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (routeContext) => FeedDiscoveryPage(
              api: api,
              topic: topic,
              onOpenPost: (id) {
                Navigator.of(routeContext).pop();
                _shell.currentState?.openFeedPost(id);
              },
            ),
          );
        },
        home: api.session == null
            ? AuthScreen(
                api: api,
                reauthenticationRequired: _reauthenticationRequired,
                onAuthenticated: () => _authenticated(api),
                onDemo: () => _authenticated(DemoApi()),
              )
            : HomeShell(
                key: _shell,
                api: api,
                onLogout: _logout,
                onLocaleChanged: _loadLocale,
              ),
      );
    }

    return ProviderScope(
      key: ValueKey(api),
      overrides: [apiProvider.overrideWithValue(api)],
      child: UiTranslations(
        messages: messages,
        locale: uiLocale,
        child: ValueListenableBuilder<SocoAppearance>(
          valueListenable: appearanceNotifier,
          builder: (_, appearance, _) =>
              ValueListenableBuilder<SocoAccentPalette>(
                valueListenable: accentPaletteNotifier,
                builder: (_, accent, _) => materialApp(appearance, accent),
              ),
        ),
      ),
    );
  }
}
