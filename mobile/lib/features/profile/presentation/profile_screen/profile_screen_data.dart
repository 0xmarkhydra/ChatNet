part of '../../../../profile_screen.dart';

/// Loading, saving and profile actions.
extension _ProfileData on _ProfileScreenState {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  void _notifyFullscreen() {
    final open = section != 'overview';
    widget.onFullscreenChanged?.call(open);
  }

  Future<void> _refreshOverview() async {
    if (mounted) _rebuild(() => _overviewRefresh++);
    if (ref.read(contactsProvider).hasError) ref.invalidate(contactsProvider);
    await Future.wait([_load(), _loadTravel()]);
  }

  /// Passport and trips load side by side; a failed refresh keeps what the
  /// tab already shows.
  Future<void> _loadTravel() async {
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_travelRevision;
    bool current() =>
        mounted && revision == _travelRevision && api.generation == epoch;
    if (!_passport.hasValue || !_trips.hasValue) {
      _rebuild(() {
        if (!_passport.hasValue) _passport = const AsyncLoading();
        if (!_trips.hasValue) _trips = const AsyncLoading();
      });
    }
    await Future.wait([
      AsyncValue.guard(() => loadTravelPassport(api)).then((value) {
        if (current() && (value.hasValue || !_passport.hasValue)) {
          _rebuild(() => _passport = value);
        }
      }),
      AsyncValue.guard(() => loadMyTrips(api)).then((value) {
        if (current() && (value.hasValue || !_trips.hasValue)) {
          _rebuild(() => _trips = value);
        }
      }),
    ]);
  }

  Future<void> _openTrip(Json trip) async {
    // Only the owner can open the full trip; a joined one is on the passport.
    if (trip['isOwner'] == false) return _openPassport();
    await openTravelTrip(context, widget.api, trip);
    if (mounted) await _loadTravel();
  }

  Future<void> _newTrip() async {
    if (await createTravelTrip(context, widget.api) && mounted) {
      await _loadTravel();
    }
  }

  Future<void> _loadPrivacy() async {
    _rebuild(() {
      privacyLoading = true;
      privacyError = '';
    });
    try {
      ref.invalidate(privacyProvider);
      final values = (await ref.read(privacyProvider.future)).toJson();
      if (!mounted) return;
      _rebuild(() {
        privacy = values;
        privacyLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      _rebuild(() {
        privacyLoading = false;
        privacyError = apiErrorKey(error);
      });
    }
  }

  // The Security view can update these records while Profile is underneath.
  // Refresh only the two settings projections, not the profile or its editors.
  Future<void> _refreshSecuritySettings() async {
    final api = widget.api;
    final generation = api.generation;
    bool current() =>
        mounted && identical(widget.api, api) && api.generation == generation;

    _rebuild(() {
      privacy = null;
      preferencesBusy = true;
      _preferencesNeedRefresh = true;
    });
    try {
      ref.invalidate(preferencesProvider);
      await Future.wait<void>([
        _loadPrivacy(),
        ref.read(preferencesProvider.future).then<void>((loaded) {
          if (!current()) return;
          _rebuild(() {
            preferences = loaded.toJson();
            _preferencesNeedRefresh = false;
          });
        }),
      ]);
    } catch (value) {
      if (current()) _showApiError(value);
    } finally {
      if (current()) _rebuild(() => preferencesBusy = false);
    }
  }

  Future<void> _changePrivacy(String key) async {
    if (privacy == null || privacyBusy || privacy![key] is! bool) return;
    await _savePrivacy({...privacy!, key: privacy![key] != true});
  }

  Future<void> _pickWhoCanMessage() async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr(context, 'account.whoCanMessage')),
        children: [
          for (final value in const ['friends', 'everyone'])
            SimpleDialogOption(
              key: ValueKey('who-can-message-$value'),
              onPressed: () => Navigator.pop(context, value),
              child: Text(tr(context, 'account.who.$value')),
            ),
        ],
      ),
    );
    if (value == null || !mounted || value == privacy?['whoCanMessage']) return;
    await _savePrivacy({...privacy!, 'whoCanMessage': value});
  }

  Future<void> _savePrivacy(Json next) async {
    _rebuild(() => privacyBusy = true);
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/privacy', next),
      );
      if (!mounted) return;
      ref.invalidate(privacyProvider);
      _rebuild(() => privacy = updated);
    } catch (error) {
      if (mounted) {
        _show(
          '${_t('ui.couldNotSaveThePrivacySettings')}: ${tr(context, apiErrorKey(error))}',
        );
      }
    } finally {
      if (mounted) _rebuild(() => privacyBusy = false);
    }
  }

  Future<void> _load() async {
    // Do not reuse failures cached on an earlier visit.
    if (ref.read(profileProvider).hasError) ref.invalidate(profileProvider);
    if (ref.read(preferencesProvider).hasError) {
      ref.invalidate(preferencesProvider);
    }
    try {
      final profileRequest = ref.read(profileProvider.future);
      final preferencesRequest = ref.read(preferencesProvider.future);
      // Observe both failures, even when the device is completely offline.
      await Future.wait<Object>([profileRequest, preferencesRequest]);
      final loadedProfile = await profileRequest;
      final loadedPreferences = await preferencesRequest;
      if (!mounted) return;
      profile = loadedProfile.toJson();
      preferences = loadedPreferences.toJson();
      _preferencesNeedRefresh = false;
      displayNameController.text = profile!['displayName']?.toString() ?? '';
      usernameController.text = profile!['username']?.toString() ?? '';
      bioController.text = profile!['bio']?.toString() ?? '';
      cityController.text = profile!['city']?.toString() ?? '';
      workplaceController.text = profile!['workplace']?.toString() ?? '';
      schoolController.text = profile!['school']?.toString() ?? '';
      _rebuild(() {
        loading = false;
        error = '';
      });
    } catch (value) {
      if (mounted) {
        _rebuild(() {
          loading = false;
          error = apiErrorKey(value);
        });
      }
    }
  }

  /// Retry after a failed load: drop the cached failure and show progress.
  void _retryLoad() {
    ref.invalidate(profileProvider);
    ref.invalidate(preferencesProvider);
    _rebuild(() {
      loading = true;
      error = '';
    });
    _load();
  }

  void _resetProfileDraft() {
    final current = profile;
    if (current == null) return;
    displayNameController.text = current['displayName']?.toString() ?? '';
    usernameController.text = current['username']?.toString() ?? '';
    bioController.text = current['bio']?.toString() ?? '';
    cityController.text = current['city']?.toString() ?? '';
    workplaceController.text = current['workplace']?.toString() ?? '';
    schoolController.text = current['school']?.toString() ?? '';
  }

  bool get _dirty =>
      profile != null &&
      (displayNameController.text.trim() !=
              (profile!['displayName']?.toString() ?? '') ||
          usernameController.text.trim().toLowerCase() !=
              (profile!['username']?.toString() ?? '') ||
          bioController.text.trim() != (profile!['bio']?.toString() ?? '') ||
          cityController.text.trim() != (profile!['city']?.toString() ?? '') ||
          workplaceController.text.trim() !=
              (profile!['workplace']?.toString() ?? '') ||
          schoolController.text.trim() !=
              (profile!['school']?.toString() ?? ''));

  void _changeSection(String next) {
    if (section == next) return;
    widget.onSearchScopeChanged?.call();
    _rebuild(() => section = next);
    _notifyFullscreen();
  }

  void _openEditor() {
    widget.onSearchScopeChanged?.call();
    _resetProfileDraft();
    _rebuild(() {
      editorReturn = section;
      section = 'editor';
    });
    _notifyFullscreen();
  }

  Future<void> _back() async {
    if (saving) return;
    if (section == 'editor' && _dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(_t('ui.unsavedChanges')),
          content: Text(_t('ui.discardChangesAndGoBack')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('storyx.keepEditing')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(context, 'editor.cancel')),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    if (!mounted) return;
    widget.onSearchScopeChanged?.call();
    _rebuild(() {
      if (section == 'editor') {
        _resetProfileDraft();
        section = editorReturn;
      } else if (['privacy', 'blocked', 'saved'].contains(section)) {
        section = 'settings';
      } else {
        section = 'overview';
      }
    });
    _notifyFullscreen();
  }

  Future<void> _saveProfile() async {
    if (saving || !_dirty) return;
    final username = usernameController.text.trim().toLowerCase();
    final displayName = displayNameController.text.trim();
    if (displayName.isEmpty) {
      _show(_t('ui.pleaseEnterADisplayName'));
      return;
    }
    if (!RegExp(
      r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$',
    ).hasMatch(username)) {
      _show(_t('ui.theUsernameNeeds332Letters'));
      return;
    }
    _rebuild(() => saving = true);
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/profile', {
          'username': username,
          'displayName': displayName,
          'bio': bioController.text.trim(),
          'city': cityController.text.trim(),
          'workplace': workplaceController.text.trim(),
          'school': schoolController.text.trim(),
        }),
      );
      await widget.api.updateUser(updated);
      if (mounted) {
        ref.invalidate(profileProvider);
        _rebuild(() {
          profile = {...profile ?? {}, ...updated};
          _resetProfileDraft();
          section = editorReturn;
        });
        _notifyFullscreen();
        _show(_t('ui.profileUpdated'));
      }
    } catch (value) {
      _showApiError(value);
    } finally {
      if (mounted) _rebuild(() => saving = false);
    }
  }

  Future<void> _updateImage(String kind) async {
    if (saving) return;
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null || !mounted || saving) return;
    _rebuild(() => saving = true);
    try {
      final bytes = await file.readAsBytes();
      final attachment = await widget.api.upload(
        'profile',
        file.name,
        lookupMimeType(file.name, headerBytes: bytes) ?? 'image/jpeg',
        bytes,
      );
      final updated = object(
        await widget.api.request('PUT', '/api/profile/media', {
          'kind': kind,
          'attachment': attachment,
        }),
      );
      if (mounted) {
        ref.invalidate(profileProvider);
        _rebuild(() => profile = {...profile ?? {}, ...updated});
      }
    } catch (value) {
      _showApiError(value);
    } finally {
      if (mounted) _rebuild(() => saving = false);
    }
  }

  Future<void> _savePreferences({
    bool? autoTranslate,
    String? target,
    String? appLocale,
  }) async {
    if (preferencesBusy || !mounted) return;
    final api = widget.api;
    final generation = api.generation;
    bool current() =>
        mounted && identical(widget.api, api) && api.generation == generation;
    _rebuild(() => preferencesBusy = true);
    try {
      // A failed refresh must not turn the old projection into a new write.
      if (_preferencesNeedRefresh) {
        ref.invalidate(preferencesProvider);
        final loaded = await ref.read(preferencesProvider.future);
        if (!current()) return;
        _rebuild(() {
          preferences = loaded.toJson();
          _preferencesNeedRefresh = false;
        });
      }
      final next = {...preferences};
      if (autoTranslate != null) next['autoTranslate'] = autoTranslate;
      if (target != null) next['targetLanguage'] = target;
      if (appLocale != null) next['appLocale'] = appLocale;
      final updated = object(
        await api.request('PUT', '/api/preferences', next),
      );
      if (!current()) return;
      ref.invalidate(preferencesProvider);
      _rebuild(() => preferences = updated);
      if (appLocale != null) {
        widget.onLocaleChanged(updated['appLocale']?.toString() ?? appLocale);
      }
    } catch (value) {
      if (current()) _showApiError(value);
    } finally {
      if (current()) _rebuild(() => preferencesBusy = false);
    }
  }

  Future<bool> _publishStory(Json body) async {
    try {
      await widget.api.request('POST', '/api/stories', body);
      if (mounted) {
        ref.invalidate(storiesProvider);
        ref.invalidate(feedProvider);
      }
      return true;
    } catch (error) {
      _showApiError(error);
      return false;
    }
  }

  Future<void> _createStory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateText: (text, background) =>
              _publishStory({'text': text.trim(), 'background': background}),
          onCreateMedia: (file) async {
            try {
              final bytes = await file.readAsBytes();
              final attachment = await widget.api.upload(
                'story',
                file.name,
                lookupMimeType(file.name, headerBytes: bytes) ??
                    'application/octet-stream',
                bytes,
              );
              return await _publishStory({'attachment': attachment});
            } catch (error) {
              _showApiError(error);
              return false;
            }
          },
        ),
      ),
    );
  }

  Future<void> _loadBlocked() async {
    if (blockedBusy) return;
    _rebuild(() {
      blockedBusy = true;
      blockedError = '';
    });
    try {
      final value = await widget.api.request('GET', '/api/users/blocked');
      final list = value is Map
          ? objects(value['users'] ?? value['blockedUsers'])
          : objects(value);
      if (mounted) _rebuild(() => blockedUsers = list);
    } catch (error) {
      if (mounted) _rebuild(() => blockedError = apiErrorKey(error));
    } finally {
      if (mounted) _rebuild(() => blockedBusy = false);
    }
  }

  Future<void> _unblock(Json person) async {
    if (blockedBusy || person['id'] is! num) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('ui.unblockThisUser')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('friend.unblock')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || blockedBusy) return;
    _rebuild(() => blockedBusy = true);
    try {
      await widget.api.request('DELETE', "/api/users/${person['id']}/block");
      if (!mounted) return;
      ref.invalidate(contactsProvider);
      _rebuild(
        () => blockedUsers.removeWhere((user) => user['id'] == person['id']),
      );
    } catch (error) {
      _showApiError(error);
    } finally {
      if (mounted) _rebuild(() => blockedBusy = false);
    }
  }

  Future<void> _openVisitor(String username) async {
    if (username.trim().isEmpty || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FeedVisitorProfile(
          api: widget.api,
          username: username,
          onOpenConversation: (room) {
            Navigator.of(context).pop();
            widget.onOpenConversation?.call(room);
          },
          onOpenPost: (post) {
            final id = (post['id'] as num?)?.toInt();
            Navigator.of(context).pop();
            if (id != null) widget.onOpenPost?.call(id);
          },
        ),
      ),
    );
  }

  void _showQr() {
    final username =
        profile?['username']?.toString() ??
        widget.api.user['username']?.toString() ??
        '';
    showProfileQr(
      context,
      username: username,
      displayName:
          profile?['displayName']?.toString() ??
          widget.api.user['displayName']?.toString() ??
          username,
      onConnect: widget.onConnect,
    );
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _showApiError(Object error) {
    if (mounted) _show(tr(context, apiErrorKey(error)));
  }

  void _openPassport() {
    final api = widget.api;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelPassportSummaryScreen(
          api: api,
          travelHubBuilder: (_) => TravelHubScreen(api: api),
        ),
      ),
    );
  }

  void _openBadges() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelBadgesScreen(api: widget.api),
      ),
    );
  }
}
