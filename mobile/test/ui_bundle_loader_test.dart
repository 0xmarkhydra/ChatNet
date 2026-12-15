import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/i18n/ui_bundle_loader.dart';
import 'package:soco/localization.dart';

Map<String, String> entries(UiBundlePayload payload) =>
    payload['messages'] as Map<String, String>;

UiBundlePayload response(UiBundlePayload payload, String prefix) => {
  'locale': payload['locale'],
  'version': payload['version'],
  'messages': {
    for (final key in entries(payload).keys) key: '$prefix$key',
    'unexpected.key': 'must not be accepted',
  },
};

void main() {
  test('real catalog fits every backend limit with complete coverage', () {
    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      final payloads = uiBundlePayloads(
        locale: locale,
        version: uiBundleVersion,
        source: uiSourceMessages,
      );
      expect(payloads.length, greaterThan(1));
      final combined = <String, String>{};
      for (final payload in payloads) {
        final batch = entries(payload);
        expect(batch, isNotEmpty);
        expect(batch.length, lessThanOrEqualTo(80));
        expect(
          utf8.encode(jsonEncode(payload)).length,
          lessThanOrEqualTo(32768),
        );
        var total = 0;
        for (final entry in batch.entries) {
          final k = utf8.encode(entry.key).length;
          final v = utf8.encode(entry.value).length;
          expect(k, lessThanOrEqualTo(100));
          expect(v, lessThanOrEqualTo(360));
          total += k + v;
          expect(combined.containsKey(entry.key), isFalse);
          combined[entry.key] = entry.value;
        }
        expect(total, lessThanOrEqualTo(24000));
      }
      expect(combined, uiSourceMessages);
      expect(
        payloads,
        uiBundlePayloads(
          locale: locale,
          version: uiBundleVersion,
          source: Map.fromEntries(uiSourceMessages.entries.toList().reversed),
        ),
      );
    }
  });

  test('splits large UTF-8 and escaped payloads by actual encoded bytes', () {
    final source = {
      for (var i = 0; i < 150; i++) 'key$i': '漢' * 120,
      for (var i = 0; i < 150; i++) 'escaped$i': 'a${'\u0001' * 359}',
    };
    final payloads = uiBundlePayloads(
      locale: 'ja',
      version: 'v1',
      source: source,
    );
    final seen = <String, String>{};
    for (final payload in payloads) {
      final batch = entries(payload);
      expect(batch, isNotEmpty);
      expect(utf8.encode(jsonEncode(payload)).length, lessThanOrEqualTo(32768));
      expect(
        batch.entries.fold<int>(
          0,
          (sum, e) =>
              sum + utf8.encode(e.key).length + utf8.encode(e.value).length,
        ),
        lessThanOrEqualTo(24000),
      );
      seen.addAll(batch);
    }
    expect(seen, source);
  });

  test('preserves exact wire batches with escaped text and Unicode', () {
    final loneHigh = String.fromCharCode(0xd83d);
    final loneLow = String.fromCharCode(0xde00);
    final source = {
      '00.emoji.😀': 'non-BMP values 🚀',
      '01.lone.$loneHigh': 'lone high: $loneHigh',
      '02.lone.$loneLow': 'lone low: $loneLow',
      '03.escape."\\': 'quote "\\, newline\n, tab\t, and null\u0000',
      for (var i = 0; i < 40; i++) 'escaped.$i': 'a${'\u0001' * 359}',
    };
    const maxBodyBytes = 32 * 1024;
    const locale = 'ja';
    const version = 'v1';
    List<int> wire(Map<String, String> batch) => utf8.encode(
      jsonEncode({'locale': locale, 'version': version, 'messages': batch}),
    );

    // Only the encoded-body limit can split this fixture, so full
    // serialization serves as an independent first-fit partition oracle.
    expect(source.length, lessThan(80));
    expect(
      source.entries.fold<int>(
        0,
        (sum, entry) =>
            sum +
            utf8.encode(entry.key).length +
            utf8.encode(entry.value).length,
      ),
      lessThan(24000),
    );
    final expected = <List<int>>[];
    var batch = <String, String>{};
    for (final key in source.keys.toList()..sort()) {
      final appended = {...batch, key: source[key]!};
      if (wire(appended).length > maxBodyBytes) {
        expected.add(wire(batch));
        batch = {key: source[key]!};
      } else {
        batch = appended;
      }
    }
    expected.add(wire(batch));

    final actual = uiBundlePayloads(
      locale: locale,
      version: version,
      source: source,
    );
    expect(actual.length, greaterThan(1));
    expect(actual.map((payload) => utf8.encode(jsonEncode(payload))), expected);
  });

  test('rejects individual entries that cannot fit the contract', () {
    expect(
      () => uiBundlePayloads(
        locale: 'en',
        version: 'v1',
        source: {'key': '漢' * 121},
      ),
      throwsArgumentError,
    );
    expect(
      () => uiBundlePayloads(
        locale: 'en',
        version: 'v1',
        source: {'k' * 101: 'value'},
      ),
      throwsArgumentError,
    );
    expect(
      () => uiBundlePayloads(
        locale: 'en',
        version: 'v' * 41,
        source: {'key': 'value'},
      ),
      throwsArgumentError,
    );
  });

  test(
    'failed batch keeps fallback and successful batches still merge',
    () async {
      final payloads = uiBundlePayloads(
        locale: 'en',
        version: uiBundleVersion,
        source: uiSourceMessages,
      );
      var calls = 0;
      final result = await loadUiBundle(
        locale: 'en',
        version: uiBundleVersion,
        source: uiSourceMessages,
        fallback: uiSourceMessages,
        isCurrent: () => true,
        fetch: (payload) async {
          calls++;
          if (calls == 2) throw StateError('offline');
          return response(payload, 'translated:');
        },
      );
      expect(calls, payloads.length);
      expect(result!.failedBatches, 1);
      expect(result.messages.containsKey('unexpected.key'), isFalse);
      for (var i = 0; i < payloads.length; i++) {
        for (final key in entries(payloads[i]).keys) {
          expect(
            result.messages[key],
            i == 1 ? uiSourceMessages[key] : 'translated:$key',
          );
        }
      }
    },
  );

  test('wrong locale or invalid entries cannot overwrite fallback', () async {
    final result = await loadUiBundle(
      locale: 'ja',
      version: 'v1',
      source: {'a': 'A', 'b': 'B'},
      fallback: {'a': 'A', 'b': 'B'},
      isCurrent: () => true,
      fetch: (_) async => {
        'locale': 'en',
        'version': 'v1',
        'messages': {'a': 'wrong'},
      },
    );
    expect(result!.failedBatches, 1);
    expect(result.messages, {'a': 'A', 'b': 'B'});
    final partial = await loadUiBundle(
      locale: 'ja',
      version: 'v1',
      source: {'a': 'A', 'b': 'B'},
      fallback: {'a': 'A', 'b': 'B'},
      isCurrent: () => true,
      fetch: (_) async => {
        'locale': 'ja',
        'version': 'v1',
        'messages': {'a': 'translated', 'b': ' '},
      },
    );
    expect(partial!.failedBatches, 1);
    expect(partial.messages, {'a': 'translated', 'b': 'B'});
  });

  test(
    'superseded locale or session stops before requesting the next batch',
    () async {
      var current = true;
      var calls = 0;
      final pending = Completer<UiBundlePayload>();
      final future = loadUiBundle(
        locale: 'en',
        version: uiBundleVersion,
        source: uiSourceMessages,
        fallback: uiSourceMessages,
        isCurrent: () => current,
        fetch: (_) {
          calls++;
          return pending.future;
        },
      );
      expect(calls, 1);
      current = false;
      pending.complete({
        'locale': 'en',
        'version': uiBundleVersion,
        'messages': {},
      });
      expect(await future, isNull);
      expect(calls, 1);
    },
  );
}
