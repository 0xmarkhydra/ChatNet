import '../../../api.dart';

/// A contact card is a plain text message holding the profile connect link
/// (`/?connect=<username>`), the same contract as the profile QR and the web client.
final _usernamePattern = RegExp(
  r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$',
);

String contactCardUrl(String username, {String origin = Api.siteUrl}) =>
    Uri.parse(
      origin,
    ).replace(path: '/', queryParameters: {'connect': username}).toString();

/// Returns the username only when the whole message is one connect link of this site.
String? contactCardUsername(String text, {String origin = Api.siteUrl}) {
  final value = text.trim();
  if (value.isEmpty || RegExp(r'\s').hasMatch(value)) return null;
  final url = Uri.tryParse(value);
  final site = Uri.parse(origin);
  if (url == null ||
      !url.hasAuthority ||
      url.scheme != site.scheme ||
      url.host != site.host ||
      url.port != site.port ||
      url.userInfo.isNotEmpty ||
      url.hasFragment ||
      url.queryParametersAll.length != 1) {
    return null;
  }
  final values = url.queryParametersAll['connect'];
  if (values == null || values.length != 1) return null;
  return _usernamePattern.hasMatch(values.first) ? values.first : null;
}
