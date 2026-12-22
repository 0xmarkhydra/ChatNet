import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/diagnostics/error_reporting.dart';

void main() {
  test('ARC-017 error lines carry the type and source, never the message', () {
    final line = redactedErrorLine(
      StateError('token=secret message from Lan'),
      'widgets library',
    );
    expect(line, 'Uncaught StateError (widgets library)');
    expect(line, isNot(contains('secret')));
    expect(line, isNot(contains('Lan')));
    expect(redactedErrorLine(Exception('x'), null), contains('(unknown)'));
  });
}
