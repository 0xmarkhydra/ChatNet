part of '../../../../contacts_screen.dart';

/// Presence, loading and friend actions.
extension _ContactsData on _ContactsScreenState {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  void _queuePresence() {
    if (_presenceTimer == null || _presenceDebounce?.isActive == true) return;
    _presenceDebounce = Timer(const Duration(milliseconds: 350), () {
      if (_refreshing || _checkingPresence) {
        _presencePending = true;
      } else {
        unawaited(_refreshPresence());
      }
    });
  }

  void _flushPresence() {
    if (!mounted || !_presencePending) return;
    _presencePending = false;
    _queuePresence();
  }

  void _syncPresence({bool refresh = true}) {
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _entityPresenceExpiry?.cancel();
    _entityPresenceExpiry = null;
    if (!widget.visible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _presenceTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (contactTab == 0 && friends.any((f) => f['offlineSince'] != null)) {
        _rebuild(() {});
      }
      if (timer.tick % 3 == 0) unawaited(_refreshPresence());
    });
    _scheduleEntityPresenceExpiry();
    if (refresh) unawaited(_refreshPresence());
  }

  // One local deadline, only while this screen is visible and current.
  void _scheduleEntityPresenceExpiry() {
    _entityPresenceExpiry?.cancel();
    _entityPresenceExpiry = null;
    final live = _liveProjection;
    if (!mounted ||
        _presenceTimer == null ||
        live == null ||
        !live.hasSnapshot) {
      return;
    }
    final delay = live.timeUntilPresenceExpiry;
    if (delay == null) return;
    _entityPresenceExpiry = Timer(delay, () {
      _entityPresenceExpiry = null;
      if (!mounted ||
          _presenceTimer == null ||
          !identical(_liveProjection, live) ||
          !live.hasSnapshot) {
        return;
      }
      live.expirePresence();
      var changed = false;
      for (final person in friends) {
        final id = person['id'];
        if (id is! int) continue;
        final presence = live.presenceFor(id);
        if (person['online'] == presence.online &&
            person['offlineSince'] == presence.offlineSince) {
          continue;
        }
        person['online'] = presence.online;
        person['offlineSince'] = presence.offlineSince;
        changed = true;
      }
      if (changed) _rebuild(() {});
      _scheduleEntityPresenceExpiry();
    });
  }

  Future<void> _refreshPresence() async {
    if (_presenceTimer == null ||
        _checkingPresence ||
        _refreshing ||
        friends.isEmpty) {
      return;
    }
    _checkingPresence = true;
    final current = friends;
    try {
      final latest = await ref.read(contactsRepositoryProvider).friends();
      if (!mounted ||
          _presenceTimer == null ||
          _refreshing ||
          current != friends) {
        return;
      }
      final visible = {
        for (final f in latest)
          if (f.blockedByMe != true && f.blockedByOther != true) f.id: f,
      };
      final live = _liveProjection;
      final renewed = live?.hasSnapshot == true
          ? <int, ({bool online, int? offlineSince})>{}
          : null;
      var changed = false;
      for (final person in friends) {
        final friend =
            person['blockedByMe'] == true || person['blockedByOther'] == true
            ? null
            : visible[person['id']];
        final active = friend?.online == true;
        final since = active ? null : friend?.offlineSince;
        final id = person['id'];
        if (renewed != null && id is int) {
          renewed[id] = (online: active, offlineSince: since);
        }
        if (person['online'] == active && person['offlineSince'] == since) {
          continue;
        }
        person['online'] = active;
        person['offlineSince'] = since;
        changed = true;
      }
      if (renewed != null) {
        live!.renewPresence(renewed);
        _scheduleEntityPresenceExpiry();
      }
      if (changed) _rebuild(() {});
    } catch (_) {
      // Keep the last snapshot during an outage and retry on reconnect or timer.
    } finally {
      _checkingPresence = false;
      _flushPresence();
    }
  }

  void _scheduleSearch(String query) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && contactTab == 4 && widget.query == query) {
        ref.read(contactSearchProvider.notifier).search(query);
      }
    });
  }

  void _selectContactTab(int index) {
    if (contactTab == index) return;
    widget.onSearchScopeChanged?.call();
    _rebuild(() {
      contactTab = index;
      if (index == 2) invitationTab = 'incoming';
    });
  }

  void _selectInvitationTab(String value) {
    if (value == invitationTab) return;
    widget.onSearchScopeChanged?.call();
    _rebuild(() => invitationTab = value);
  }

  bool _matchesPerson(Json person) {
    final query = widget.query.trim().toLowerCase();
    return query.isEmpty ||
        "${person['displayName'] ?? ''} ${person['username'] ?? ''} ${person['nickname'] ?? ''}"
            .toLowerCase()
            .contains(query);
  }

  Future<void> _loadInvitations() async {
    if (_inviteStatus == _InviteStatus.loading) return;
    final api = widget.api;
    final generation = api.generation;
    bool current() =>
        mounted && identical(widget.api, api) && api.generation == generation;

    _rebuild(() => _inviteStatus = _InviteStatus.loading);
    try {
      final result = await api.request('GET', '/api/friends/requests');
      if (!current()) return;
      if (result is! List) throw const FormatException();
      _rebuild(() {
        requests = objects(result);
        _inviteStatus = _InviteStatus.ready;
      });
    } catch (_) {
      if (current()) _rebuild(() => _inviteStatus = _InviteStatus.failed);
    }
  }

  Future<void> _load() async {
    if (_refreshing) return;
    unawaited(_loadInvitations());
    _rebuild(() {
      _refreshing = true;
      loading = true;
      error = '';
    });
    try {
      final live = ref.read(liveContactsRepositoryProvider);
      final liveLoaded = await live.sync();
      ContactsSnapshot? snapshot;
      if (!liveLoaded) {
        ref.invalidate(contactsProvider);
        snapshot = await ref.read(contactsProvider.future);
      }
      List<Json> nextSuggestions = [];
      if (liveLoaded) {
        try {
          nextSuggestions = (await ref.read(contactsRepositoryProvider).suggestions())
              .map((person) => person.toJson()).toList();
        } catch (_) {
          // Suggestions are optional.
        }
      } else {
        nextSuggestions = snapshot!.suggestions.map((person) => person.toJson()).toList();
      }
      List<Json> personalContacts = [];
      if (!liveLoaded) {
        try {
          personalContacts = objects(
            await widget.api.request('GET', '/api/contacts'),
          );
        } catch (_) {
          // The directory remains usable if contact metadata is unavailable.
        }
      }
      if (!mounted) return;
      final projection = liveLoaded ? live.project() : null;
      final nextFriends = projection?.friends ?? snapshot!.friends;
      _rebuild(() {
        contactMetadata = projection?.metadata ?? {
          for (final record in personalContacts)
            if (record['id'] is num) (record['id'] as num).toInt(): record,
        };
        friends = nextFriends.map((friend) {
          final item = friend.toJson();
          final id = (item['id'] as num?)?.toInt();
          final meta = id == null ? null : contactMetadata[id];
          return <String, dynamic>{
            ...item,
            if (meta != null) ...{
              'nickname': meta['nickname'] ?? '',
              'favorite': meta['favorite'] == true,
            },
          };
        }).toList();
        suggestions = nextSuggestions;
        loading = false;
        error = '';
      });
      _liveProjection = liveLoaded ? live : null;
      _scheduleEntityPresenceExpiry();
      await _loadGroups();
    } catch (value) {
      if (mounted) {
        _rebuild(() {
          loading = false;
          error = value.toString();
        });
      }
    } finally {
      if (mounted) _rebuild(() => _refreshing = false);
      _flushPresence();
    }
  }

  void _showLiveContacts(LiveContactsRepository live) {
    if (!mounted || !live.isCurrent) return;
    final projection = live.project();
    _rebuild(() {
      contactMetadata = projection.metadata;
      friends = projection.friends.map((friend) {
        final item = friend.toJson();
        final meta = contactMetadata[friend.id];
        return <String, dynamic>{
          ...item,
          'nickname': meta?['nickname'] ?? '',
          'favorite': meta?['favorite'] == true,
        };
      }).toList();
    });
    _liveProjection = live;
    _scheduleEntityPresenceExpiry();
  }

  Future<void> _refreshLiveContacts(LiveContactsRepository live) async {
    try {
      if (await live.sync()) _showLiveContacts(live);
    } catch (_) {
      // Keep the last authorized snapshot until the next reconnect.
    }
  }

  Future<void> _loadGroups() async {
    if (groupLoading) return;
    if (mounted) {
      _rebuild(() {
        groupLoading = true;
        groupError = '';
      });
    }
    try {
      final data = await Future.wait([
        widget.api.request('GET', '/api/conversations?type=group&limit=100'),
        widget.api.request('GET', '/api/conversations?limit=100'),
      ]);
      if (!mounted) return;
      final currentGroups = objects(data[0]);
      final conversations = objects(data[1]);
      final friendsById = friends.map((friend) => friend['id']).toSet();
      final friendsByUsername = friends
          .map((friend) => (friend['username']?.toString() ?? '').toLowerCase())
          .toSet();
      _rebuild(() {
        groups = currentGroups
            .where((room) => room['type'] == 'group')
            .toList();
        otherContacts = conversations
            .where(
              (room) =>
                  room['type'] == 'direct' &&
                  !friendsById.contains(room['otherUserId']) &&
                  !friendsByUsername.contains(
                    (room['otherUsername']?.toString() ?? '').toLowerCase(),
                  ),
            )
            .toList();
        groupLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      _rebuild(() {
        groupLoading = false;
        groupError = '${_t('ui.couldNotLoadTheGroups')}: $error';
      });
    }
  }

  String _relationship(int id) {
    if (friends.any((item) => item['id'] == id)) return 'accepted';
    final request = requests.where((item) => item['id'] == id);
    if (request.isEmpty) return 'none';
    return request.first['direction'] == 'incoming' ? 'incoming' : 'outgoing';
  }

  Future<void> _act(Json person, {bool decline = false}) async {
    if (busyId != null || _inviteStatus != _InviteStatus.ready) return;
    final id = (person['id'] as num).toInt();
    final relationship = _relationship(id);
    _rebuild(() => busyId = id);
    try {
      if (decline || relationship == 'outgoing') {
        await widget.api.request(
          'DELETE',
          '/api/friends/$id?direction=$relationship',
        );
      } else if (relationship == 'incoming') {
        await widget.api.request('POST', '/api/friends/$id/accept');
      } else if (relationship == 'none') {
        await widget.api.request('POST', '/api/friends/$id');
      }
      await _load();
    } catch (value) {
      _show(value.toString());
    } finally {
      if (mounted) _rebuild(() => busyId = null);
    }
  }

  Json _metadataFor(Json person) {
    final id = (person['id'] as num?)?.toInt();
    return id == null ? <String, dynamic>{} : (contactMetadata[id] ?? {});
  }

  Future<void> _editMetadata(Json person, String field) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    final previous = _metadataFor(person);
    final next = <String, dynamic>{
      'nickname': previous['nickname']?.toString() ?? '',
      'note': previous['note']?.toString() ?? '',
      'favorite': previous['favorite'] == true,
    };
    if (field == 'favorite') {
      next['favorite'] = !(next['favorite'] == true);
    } else {
      final value = await showContactMetadataEditor(
        context,
        field: field,
        initialValue: next[field]?.toString() ?? '',
      );
      if (value == null) return;
      next[field] = value;
    }
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/contacts/$id', next),
      );
      if (!mounted) return;
      _rebuild(() {
        contactMetadata[id] = {...next, ...updated, 'id': id};
        for (final friend in friends) {
          if (friend['id'] == id) {
            friend['nickname'] = contactMetadata[id]?['nickname'];
            friend['favorite'] = contactMetadata[id]?['favorite'] == true;
          }
        }
      });
      _show(_t('ui.contactUpdated'));
    } catch (error) {
      _show('${_t('ui.couldNotUpdateTheContact')}: $error');
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String action,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(_t('common.cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(action, style: const TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _removeFriend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    if (!await _confirmAction(
      title: _t('ui.removeFriend'),
      message: _t(
        'ui.removeFromYourFriends',
      ).replaceFirst('{name}', '${person['username'] ?? ''}'),
      action: _t('friend.unfriend'),
    )) {
      return;
    }
    try {
      await widget.api.request('DELETE', '/api/friends/$id?direction=accepted');
      await _load();
      _show(_t('ui.friendRemoved'));
    } catch (error) {
      _show('${_t('ui.couldNotRemoveTheFriend')}: $error');
    }
  }

  Future<void> _toggleBlock(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    final wasBlocked = person['blockedByMe'] == true;
    if (!await _confirmAction(
      title: wasBlocked ? _t('ui.unblock') : _t('ui.blockThisUser'),
      message: wasBlocked
          ? _t(
              'ui.unblock2',
            ).replaceFirst('{name}', '${person['username'] ?? ''}')
          : _t('ui.whileBlockedYouCannotMessageCall'),
      action: wasBlocked ? _t('friend.unblock') : _t('friend.block'),
    )) {
      return;
    }
    try {
      await widget.api.request(
        wasBlocked ? 'DELETE' : 'POST',
        '/api/users/$id/block',
      );
      if (!mounted) return;
      _rebuild(() {
        // A block ends the friendship on the server; the old chat stays.
        if (!wasBlocked) {
          friends.removeWhere((friend) => friend['id'] == id);
        } else {
          for (final friend in friends) {
            if (friend['id'] == id) friend['blockedByMe'] = false;
          }
        }
      });
      _show(wasBlocked ? _t('ui.unblocked') : _t('ui.userBlocked'));
    } catch (error) {
      _show('${_t('ui.couldNotChangeTheBlockStatus')}: $error');
    }
  }

  Future<void> _reportFriend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    var reason = 'spam';
    var details = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: Text(tr(dialogContext, 'friend.report')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: reason,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'friend.reportReason'),
                ),
                items: [
                  for (final value in const [
                    'spam',
                    'harassment',
                    'impersonation',
                    'other',
                  ])
                    DropdownMenuItem(
                      value: value,
                      child: Text(tr(dialogContext, 'friend.reason.$value')),
                    ),
                ],
                onChanged: (value) => refresh(() => reason = value ?? 'spam'),
              ),
              TextField(
                onChanged: (value) => details = value,
                maxLength: 1000,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'friend.reportDetails'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr(dialogContext, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr(dialogContext, 'friend.reportSend')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    details = details.trim();
    try {
      await widget.api.request('POST', '/api/users/$id/report', {
        'reason': reason,
        'details': details,
      });
      if (mounted) _show(tr(context, 'friend.reportSent'));
    } catch (_) {
      if (mounted) _show(tr(context, 'friend.reportFailed'));
    }
  }

  Future<void> _showFriendProfile(Json person) async {
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (sheetContext) => ContactFriendProfileSheet(
          person: person,
          metadata: _metadataFor(person),
          api: widget.api,
          onViewProfile: () {
            Navigator.pop(sheetContext);
            Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => FeedVisitorProfile(
                  api: widget.api,
                  username: person['username']?.toString() ?? '',
                  onOpenConversation: widget.onOpenConversation,
                ),
              ),
            );
          },
          onMessage: () {
            Navigator.pop(sheetContext);
            _message(person);
          },
          onUpdateMetadata: (field) async {
            Navigator.pop(sheetContext);
            await _editMetadata(person, field);
          },
          onUnfriend: () async {
            Navigator.pop(sheetContext);
            await _removeFriend(person);
          },
          onBlock: () async {
            Navigator.pop(sheetContext);
            await _toggleBlock(person);
          },
          onReport: () async {
            Navigator.pop(sheetContext);
            await _reportFriend(person);
          },
          onCallHistory: () async {
            Navigator.pop(sheetContext);
            try {
              final room = object(
                await widget.api.request('POST', '/api/conversations/direct', {
                  'username': person['username'],
                }),
              );
              if (!mounted) return;
              await openConversationCallHistory(
                context,
                api: widget.api,
                conversation: {
                  ...room,
                  if (room['name'] == null) 'name': person['displayName'],
                },
              );
            } catch (_) {
              if (mounted) _show(tr(context, 'calls.history.openFailed'));
            }
          },
        ),
      ),
    );
  }

  Future<void> _message(Json person) async {
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': person['username'],
        }),
      );
      widget.onOpenConversation(room);
    } catch (value) {
      _show(value.toString());
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}
