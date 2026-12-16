import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'core/theme/dark_mode.dart';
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
  // Initialize Shad before MaterialApp mounts its deeply nested web builder.
  final _shadTheme = socoShadTheme;
  late Api api = widget.api;
  final _shell = GlobalKey<HomeShellState>();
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
      final prefs = preference == null
          ? object(await client.request('GET', '/api/preferences'))
          : null;
      if (!isCurrent()) return;
      final locale = _effectiveLocale(
        preference ?? prefs?['appLocale']?.toString() ?? 'auto',
      );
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
    return ProviderScope(
      key: ValueKey(api),
      overrides: [apiProvider.overrideWithValue(api)],
      child: UiTranslations(
        messages: messages,
        locale: uiLocale,
        child: MaterialApp(
          title: 'Sovo',
          debugShowCheckedModeBanner: false,
          theme: buildSocoTheme(),
          builder: (context, child) => DarkModeScope(
            child: ShadTheme(
              data: _shadTheme,
              child: ShadAppBuilder(child: child),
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
        ),
      ),
    );
  }
}
