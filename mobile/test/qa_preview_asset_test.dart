import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo/qa_preview_main.dart' show createQaPreviewApi;

void main() {
  test('QA preview fixture media does not require unpackaged demo files', () {
    final origin = Uri.parse('http://127.0.0.1:5189/');
    final api = createQaPreviewApi(assetsBase: origin);
    final cover = origin.resolve('assets/assets/profile-cover.jpg').toString();
    final attachments = [
      for (final post in api.posts)
        if (post['attachments'] is List)
          ...(post['attachments'] as List).whereType<Map>(),
      for (final story in api.stories)
        if (story['attachment'] is Map) story['attachment'] as Map,
    ];
    expect(attachments, isNotEmpty);
    for (final attachment in attachments) {
      expect(attachment['url'], cover);
    }
    expect(api.user['avatarUrl'], isNull);
    expect(
      createQaPreviewApi(assetsBase: origin, signedIn: false).session,
      isNull,
    );
  });

  testWidgets('QA Preview cover uses the true JPEG asset path', (tester) async {
    final asset = await rootBundle.load('assets/profile-cover.jpg');
    expect(
      asset.buffer.asUint8List(asset.offsetInBytes, 3),
      orderedEquals([0xff, 0xd8, 0xff]),
    );
  });
}
