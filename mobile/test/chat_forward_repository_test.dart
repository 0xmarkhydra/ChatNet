import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chatnet_repositories.dart';

/// SOCCO-159: forwarding lives in the chat repository, apart from the sheet.
class _ForwardApi extends Api {
  _ForwardApi({this.failUpload = false});
  final bool failUpload;
  final downloads = <String>[];
  final uploads = <String>[];
  final posts = <String, Json?>{};

  @override
  Future<Uint8List> downloadForForward(Json attachment) async {
    downloads.add(attachment['url'].toString());
    return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  }

  @override
  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) async {
    if (failUpload) throw const ApiError('Tải tệp thất bại');
    uploads.add('$scope|$name|$contentType|${bytes.length}');
    return {'id': 'new-$name', 'name': name, 'contentType': contentType};
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    posts['$method $path'] = body;
    return {'id': 1};
  }
}

void main() {
  test('a text message is posted as forwarded with no attachments', () async {
    final api = _ForwardApi();
    await ChatRepository(api).forwardMessage({'text': 'Hẹn 9 giờ'}, 7);
    final body = api.posts['POST /api/conversations/7/messages']!;
    expect(body['text'], 'Hẹn 9 giờ');
    expect(body['forwarded'], isTrue);
    expect(body['attachments'], isEmpty);
    expect(body['clientId'], isNotEmpty);
    expect(api.downloads, isEmpty);
  });

  test('attachments are copied into new uploads before posting', () async {
    final api = _ForwardApi();
    await ChatRepository(api).forwardMessage({
      'text': '',
      'attachments': [
        {
          'url': 'https://media.example.invalid/a.pdf',
          'name': 'a.pdf',
          'contentType': 'application/pdf',
        },
        {'url': 'https://media.example.invalid/b', 'name': 'b.png'},
      ],
    }, 3);
    expect(api.downloads, hasLength(2));
    expect(api.uploads, [
      'chat|a.pdf|application/pdf|8',
      // No stored type: it is read from the file name.
      'chat|b.png|image/png|8',
    ]);
    final sent = api.posts['POST /api/conversations/3/messages']!;
    expect((sent['attachments'] as List).map((item) => item['id']), [
      'new-a.pdf',
      'new-b.png',
    ]);
  });

  test('a failed copy posts nothing', () async {
    final api = _ForwardApi(failUpload: true);
    await expectLater(
      ChatRepository(api).forwardMessage({
        'text': 'x',
        'attachments': [
          {'url': 'https://media.example.invalid/a', 'name': 'a.jpg'},
        ],
      }, 3),
      throwsA(isA<ApiError>()),
    );
    expect(api.posts, isEmpty);
  });
}
