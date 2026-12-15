import 'dart:convert';

const _maxMessages = 80; // Below the 160-entry limit; leave room for AI output.
const _maxKeyBytes = 100;
const _maxValueBytes = 360;
const _maxTextBytes = 24000;
const _maxBodyBytes = 32 * 1024;

typedef UiBundlePayload = Map<String, dynamic>;
typedef UiBundleResult = ({Map<String, String> messages, int failedBatches});

int _bytes(String text) => utf8.encode(text).length;

/// Match backend/cmd/translate/i18n.go without changing the API contract.
/// The backend cache already includes the locale, version and message contents.
List<UiBundlePayload> uiBundlePayloads({
  required String locale,
  required String version,
  required Map<String, String> source,
}) {
  if (version.trim().isEmpty || _bytes(version) > 40) {
    throw ArgumentError('Invalid UI bundle version');
  }
  final result = <UiBundlePayload>[];
  var batch = <String, String>{};
  var textBytes = 0;
  UiBundlePayload payload(Map<String, String> messages) => {
    'locale': locale,
    'version': version,
    'messages': messages,
  };
  final envelopeBytes = _bytes(jsonEncode(payload({})));
  final wireEncoder = JsonUtf8Encoder();
  var bodyBytes = envelopeBytes;
  for (final key in source.keys.toList()..sort()) {
    final value = source[key]!;
    final keyBytes = _bytes(key);
    final valueBytes = _bytes(value);
    if (key.trim().isEmpty ||
        keyBytes > _maxKeyBytes ||
        value.trim().isEmpty ||
        valueBytes > _maxValueBytes) {
      throw ArgumentError('Invalid UI bundle entry: $key');
    }
    // A single-entry object's braces are already counted in the envelope.
    final pairBytes = wireEncoder.convert({key: value}).length - 2;
    if (batch.length >= _maxMessages ||
        textBytes + keyBytes + valueBytes > _maxTextBytes ||
        bodyBytes + pairBytes + (batch.isEmpty ? 0 : 1) > _maxBodyBytes) {
      result.add(payload(batch));
      batch = {};
      textBytes = 0;
      bodyBytes = envelopeBytes;
    }
    bodyBytes += pairBytes + (batch.isEmpty ? 0 : 1);
    batch[key] = value;
    textBytes += keyBytes + valueBytes;
  }
  if (batch.isNotEmpty) result.add(payload(batch));
  return result;
}

/// Fetch sequentially to avoid spiking the translation service. Failed batches
/// retain the supplied fallback, while successful batches are merged once.
Future<UiBundleResult?> loadUiBundle({
  required String locale,
  required String version,
  required Map<String, String> source,
  required Map<String, String> fallback,
  required Future<UiBundlePayload> Function(UiBundlePayload) fetch,
  required bool Function() isCurrent,
}) async {
  final messages = {...fallback};
  var failedBatches = 0;
  for (final payload in uiBundlePayloads(
    locale: locale,
    version: version,
    source: source,
  )) {
    if (!isCurrent()) return null;
    try {
      final response = await fetch(payload);
      if (!isCurrent()) return null;
      final translated = response['messages'];
      if (response['locale'] != locale ||
          response['version'] != version ||
          translated is! Map) {
        failedBatches++;
        continue;
      }
      var incomplete = false;
      for (final key in (payload['messages'] as Map<String, String>).keys) {
        final value = translated[key];
        if (value is String && value.trim().isNotEmpty) {
          messages[key] = value;
        } else {
          incomplete = true;
        }
      }
      if (incomplete) failedBatches++;
    } catch (_) {
      if (!isCurrent()) return null;
      failedBatches++;
    }
  }
  if (!isCurrent()) return null;
  return (messages: messages, failedBatches: failedBatches);
}
