import 'dart:convert';

import '../../../api.dart';

/// Password and two-factor calls of the signed-in account.
class AccountSecurity {
  const AccountSecurity(this.api);

  final Api api;

  /// The API client does not renew the session on `/api/auth/` paths, because
  /// a 401 there can also mean a wrong password or code. Only a rejected
  /// session is renewed here, and the server refuses it before any change.
  Future<Json> _send(String method, String path, [Json? body]) async {
    try {
      return object(await api.request(method, path, body));
    } on ApiError catch (error) {
      if (error.status != 401 || isWrongProof(error) || api.session == null) {
        rethrow;
      }
      await api.refreshToken();
      return object(await api.request(method, path, body));
    }
  }

  /// `hasPassword` and `changedAt`.
  Future<Json> password() => _send('GET', '/api/auth/password');

  /// Emails a code and returns the token that belongs to it.
  Future<String> sendPasswordCode() async =>
      '${(await _send('POST', '/api/auth/password/code'))['token']}';

  Future<void> changePassword(Json body) =>
      _send('PUT', '/api/auth/password', body);

  /// `enabled` and `recoveryCodesRemaining`.
  Future<Json> twoFactor() => _send('GET', '/api/auth/2fa');

  /// `secret` and `otpauthUrl`.
  Future<Json> setUpTwoFactor() => _send('POST', '/api/auth/2fa/setup');

  /// [action] is `enable`, `recovery-codes` or `disable`.
  Future<List<String>> confirmTwoFactor(String action, String code) async {
    final result = await _send('POST', '/api/auth/2fa/$action', {'code': code});
    return [for (final value in result['recoveryCodes'] ?? const []) '$value'];
  }
}

bool isWrongTwoFactorCode(Object error) =>
    error is ApiError &&
    error.status == 401 &&
    error.message.contains('two-factor');

bool isWrongProof(Object error) =>
    isWrongTwoFactorCode(error) ||
    (error is ApiError &&
        error.status == 401 &&
        error.message.contains('password verification'));

/// Copy key of a failed password or two-factor call.
String accountErrorKey(Object error) {
  if (isWrongTwoFactorCode(error)) return 'account.errorTwoFactor';
  if (isWrongProof(error)) return 'account.errorProof';
  return switch (error is ApiError ? error.status : null) {
    400 => 'account.errorInvalid',
    409 => 'account.errorChanged',
    410 => 'account.errorExpired',
    429 => 'account.errorTooMany',
    _ => 'account.errorUnavailable',
  };
}

/// The server counts bytes, not characters.
bool validNewPassword(String value) {
  final length = utf8.encode(value).length;
  return length >= 8 && length <= 72;
}

/// `minhanh@example.com` becomes `mi•••@example.com`.
String maskEmail(String email) {
  final at = email.indexOf('@');
  if (at < 1) return email;
  return '${email.substring(0, at < 3 ? 1 : 2)}•••${email.substring(at)}';
}
