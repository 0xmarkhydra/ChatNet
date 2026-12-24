/// Serializes the single secure credential slot across in-flight session changes.
final class SessionCredentialStore {
  SessionCredentialStore({
    required this.read,
    required this.write,
    required this.delete,
  });

  static const credentialKey = 'soco.session';
  static const _signedOut = '{"revoked":true}';

  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;
  final Future<void> Function(String key) delete;
  Future<void> _tail = Future<void>.value();

  Future<T> serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<bool> isRevoked(String? scope) async =>
      scope != null && await read('soco.revoked.$scope') != null;

  /// Call inside [serial]. Keep pending drafts in their original scope.
  /// A credential that changed owners must never be deleted by an old session.
  Future<void> invalidate(
    String? scope,
    bool Function(String? stored) ownsStoredCredential,
  ) async {
    var marked = false;
    if (scope != null) {
      try {
        await write('soco.revoked.$scope', '1');
        marked = true;
      } catch (_) {
        // A backend that rejected this write may still allow deletion.
      }
    }
    try {
      final stored = await read(credentialKey);
      if (stored == null || !ownsStoredCredential(stored)) return;
    } catch (_) {
      if (marked) return;
      rethrow;
    }
    try {
      await delete(credentialKey);
    } catch (_) {
      if (marked) return;
      // Some secure-storage backends fail deletion but allow an overwrite.
      await write(credentialKey, _signedOut);
    }
  }
}
