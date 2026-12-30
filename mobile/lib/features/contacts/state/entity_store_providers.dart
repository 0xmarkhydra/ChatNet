import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api.dart';
import '../../../core/api/entity_store.dart';
import '../../../state/app_providers.dart';
import '../data/live_contacts_repository.dart';

/// Hands out one [EntityStore] per [Api.generation]. A logout or revoked
/// session bumps the generation, so the next read gets an empty store and the
/// previous account's entities are disposed, never shown.
class SessionEntityStore {
  SessionEntityStore(this._api);

  final Api _api;
  EntityStore? _store;
  int? _generation;

  EntityStore get current {
    if (_store == null || _generation != _api.generation) {
      _store?.dispose();
      _store = EntityStore();
      _generation = _api.generation;
    }
    return _store!;
  }

  void dispose() => _store?.dispose();
}

final sessionEntityStoreProvider = Provider<SessionEntityStore>((ref) {
  final holder = SessionEntityStore(ref.watch(apiProvider));
  ref.onDispose(holder.dispose);
  return holder;
});

final liveContactsRepositoryProvider = Provider<LiveContactsRepository>((ref) {
  return LiveContactsRepository(
    ref.watch(apiProvider),
    ref.watch(sessionEntityStoreProvider).current,
  );
});
