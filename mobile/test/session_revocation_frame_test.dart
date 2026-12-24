import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/api/session_revocation_frame.dart';

void main() {
  test('detects the server frame only when its blank delimiter arrives', () {
    final frame = SessionRevocationFrame();
    expect(frame.addLine('event: session-revoked'), isFalse);
    expect(frame.addLine('data: {}'), isFalse);
    expect(frame.addLine(''), isTrue);
    expect(frame.addLine(''), isFalse);
  });

  test(
    'accepts exact values with optional SSE spacing and JSON whitespace',
    () {
      final frame = SessionRevocationFrame();
      expect(frame.addLine('data:\t{ \t }  '), isFalse);
      expect(frame.addLine(': heartbeat'), isFalse);
      expect(frame.addLine('event:session-revoked'), isFalse);
      expect(frame.addLine(''), isTrue);
    },
  );

  const invalidFrames = <String, List<String>>{
    'unnamed empty object': ['data: {}'],
    'typed ordinary update': ['data: {"type":"session-revoked"}'],
    'nonempty object': ['event: session-revoked', 'data: {"a": 1}'],
    'invalid JSON': ['event: session-revoked', 'data: {'],
    'extra JSON': ['event: session-revoked', 'data: {}{}'],
    'empty array': ['event: session-revoked', 'data: []'],
    'no data field': ['event: session-revoked'],
    'wrong event name': ['event: update', 'data: {}'],
    'wrong event case': ['event: Session-Revoked', 'data: {}'],
    'event name has extra whitespace': ['event:  session-revoked', 'data: {}'],
    'duplicate event': [
      'event: session-revoked',
      'event: session-revoked',
      'data: {}',
    ],
    'duplicate data': ['event: session-revoked', 'data: {}', 'data: {}'],
    'bare data after valid data': [
      'event: session-revoked',
      'data: {}',
      'data',
    ],
    'name split across records': ['event: session-revoked', '', 'data: {}'],
    'data split across records': ['data: {}', '', 'event: session-revoked'],
  };

  for (final fixture in invalidFrames.entries) {
    test('rejects ${fixture.key} and resets for the next record', () {
      final frame = SessionRevocationFrame();
      for (final line in [...fixture.value, '']) {
        expect(frame.addLine(line), isFalse);
      }
      expect(frame.addLine('event: session-revoked'), isFalse);
      expect(frame.addLine('data: {}'), isFalse);
      expect(frame.addLine(''), isTrue);
    });
  }

  test(
    'handles chunked UTF-8 and CRLF but never flushes partial EOF',
    () async {
      final bytes = utf8.encode(
        ': caf\u00e9\r\n\r\n'
        'event: session-revoked\r\ndata: {}\r\n\r\n'
        'event: session-revoked\r\ndata: {}\r\n',
      );
      final frame = SessionRevocationFrame();
      final results =
          await Stream<List<int>>.fromIterable(bytes.map((byte) => [byte]))
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .map(frame.addLine)
              .toList();

      expect(results.where((matched) => matched), hasLength(1));
      expect(results.last, isFalse);
    },
  );
}
