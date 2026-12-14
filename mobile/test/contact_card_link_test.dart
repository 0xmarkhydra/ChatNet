import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/models/contact_card_link.dart';

const _origin = 'https://chat.example.test';

void main() {
  test('round-trips a username', () {
    final url = contactCardUrl('alice.b', origin: _origin);
    expect(url, 'https://chat.example.test/?connect=alice.b');
    expect(contactCardUsername(url, origin: _origin), 'alice.b');
    expect(
      contactCardUsername('  $url  ', origin: _origin),
      'alice.b',
    );
  });

  test('rejects anything that is not exactly one connect link of this site', () {
    for (final text in [
      'hello https://chat.example.test/?connect=alice',
      'https://other.example.test/?connect=alice',
      'https://chat.example.test/?connect=alice&x=1',
      'https://chat.example.test/?connect=alice&connect=bob',
      'https://chat.example.test/?connect=a',
      'https://chat.example.test/?connect=-alice',
      'https://chat.example.test/?connect=alice#frag',
      'https://chat.example.test/post/1',
      'connect=alice',
      '',
    ]) {
      expect(contactCardUsername(text, origin: _origin), isNull, reason: text);
    }
  });
}
