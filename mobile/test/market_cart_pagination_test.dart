import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/data/market_read_repository.dart';

const first = '/api/marketplace/cart?limit=200&versioned=1';
String cursorPath(String cursor) =>
    '$first&cursor=${Uri.encodeComponent(cursor)}';

class _CartApi extends Api {
  _CartApi(this.readPage);
  final FutureOr<Json> Function(String) readPage;
  final reads = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'GET');
    expect(body, isNull);
    reads.add(path);
    return readPage(path);
  }
}

List<Json> rows(int start, int count) =>
    List.generate(count, (i) => {'id': start + i, 'quantity': 1});
Json page(List<Json> items, String? cursor, String version) => {
  'items': items,
  'nextCursor': cursor,
  'cartVersion': version,
};

void main() {
  test('complete 401-line snapshot traverses three encoded pages', () async {
    final api = _CartApi(
      (path) => switch (path) {
        first => page(rows(1, 200), '2026-12-31T00:00:00Z/200', 'stable'),
        final p when p == cursorPath('2026-12-31T00:00:00Z/200') => page(
          rows(201, 200),
          'second/400',
          'stable',
        ),
        final p when p == cursorPath('second/400') => page(
          rows(401, 1),
          null,
          'stable',
        ),
        _ => throw StateError(path),
      },
    );
    addTearDown(api.dispose);
    final result = await readMarketCart(api, isCurrent: () => true);
    expect(result!.map((r) => r['id']), List.generate(401, (i) => i + 1));
    expect(api.reads, [
      first,
      cursorPath('2026-12-31T00:00:00Z/200'),
      cursorPath('second/400'),
    ]);
  });

  test(
    'version mismatch restarts once and commits only the fresh snapshot',
    () async {
      var attempt = 0;
      final api = _CartApi((path) {
        if (path == first) {
          attempt++;
          return page(
            rows(attempt == 1 ? 1 : 1001, 200),
            'next',
            attempt == 1 ? 'old' : 'fresh',
          );
        }
        return page(rows(1201, 1), null, 'fresh');
      });
      addTearDown(api.dispose);
      final result = await readMarketCart(api, isCurrent: () => true);
      expect(result!.map((r) => r['id']), List.generate(201, (i) => 1001 + i));
      expect(api.reads, [first, cursorPath('next'), first, cursorPath('next')]);
    },
  );

  test('repeated version change fails closed after one restart', () async {
    var attempt = 0;
    final api = _CartApi((path) {
      if (path == first) return page(rows(1, 200), 'next', 'v${++attempt}');
      return page(rows(201, 1), null, 'different');
    });
    addTearDown(api.dispose);
    await expectLater(
      readMarketCart(api, isCurrent: () => true),
      throwsA(isA<MarketCartIncomplete>()),
    );
    expect(api.reads, [first, cursorPath('next'), first, cursorPath('next')]);
  });

  test('only short legacy cart may omit the cursor', () async {
    final small = _CartApi((_) => {'items': rows(1, 199)});
    addTearDown(small.dispose);
    expect((await readMarketCart(small, isCurrent: () => true))!.length, 199);
    final full = _CartApi((_) => {'items': rows(1, 200)});
    addTearDown(full.dispose);
    await expectLater(
      readMarketCart(full, isCurrent: () => true),
      throwsA(isA<MarketCartIncomplete>()),
    );
  });

  for (final (label, next) in <(String, Json)>[
    ('duplicate id', page(rows(200, 1), null, 'stable')),
    ('repeated cursor', page(rows(201, 200), 'next', 'stable')),
    ('missing version', {'items': rows(201, 1), 'nextCursor': null}),
    ('empty continuation', page([], null, 'stable')),
    (
      'malformed item',
      page(
        [
          {'id': 0},
        ],
        null,
        'stable',
      ),
    ),
  ]) {
    test('rejects $label without exposing partial items', () async {
      final api = _CartApi(
        (path) => path == first ? page(rows(1, 200), 'next', 'stable') : next,
      );
      addTearDown(api.dispose);
      await expectLater(
        readMarketCart(api, isCurrent: () => true),
        throwsA(isA<MarketCartIncomplete>()),
      );
      expect(api.reads, [first, cursorPath('next')]);
    });
  }

  test(
    'session change while reading a page stops without extra request',
    () async {
      final gate = Completer<Json>();
      var current = true;
      final api = _CartApi((path) => gate.future);
      addTearDown(api.dispose);
      final pending = readMarketCart(api, isCurrent: () => current);
      expect(api.reads, [first]);
      current = false;
      gate.complete(page(rows(1, 200), 'next', 'stable'));
      expect(await pending, isNull);
      expect(api.reads, [first]);
    },
  );

  test(
    'later-page transport failure is not a successful partial cart',
    () async {
      final api = _CartApi((path) {
        if (path == first) return page(rows(1, 200), 'next', 'stable');
        throw const ApiError('offline', 503);
      });
      addTearDown(api.dispose);
      await expectLater(
        readMarketCart(api, isCurrent: () => true),
        throwsA(isA<ApiError>()),
      );
      expect(api.reads, [first, cursorPath('next')]);
    },
  );
}
