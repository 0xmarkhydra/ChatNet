import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../app.dart';
import '../demo.dart';

/// Dedicated UI QA entrypoint, never used by the production entrypoint.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final endpoint = Uri.parse(Api.baseUrl);
  if (!kDebugMode ||
      endpoint.scheme != 'http' ||
      endpoint.host != '127.0.0.1') {
    throw StateError('QA preview requires debug mode and a loopback API.');
  }
  runApp(
    SocoApp(
      api: _createQaApi(signedIn: Uri.base.queryParameters['auth'] != '1'),
    ),
  );
}

_QaProfileApi _createQaApi({bool signedIn = true}) {
  final api = _QaProfileApi();
  api.session = {
    'user': {...api.user, 'email': 'qa@soco.local'},
  };
  final image = Uri.base.resolve('assets/assets/profile-cover.png').toString();
  for (final post in api.posts) {
    final attachments = post['attachments'];
    if (attachments is List) {
      for (final item in attachments) {
        if (item is Map) item['url'] = image;
      }
    }
  }
  for (final story in api.stories) {
    final item = story['attachment'];
    if (item is Map) item['url'] = image;
  }
  for (final list in api.messages.values) {
    for (final item in list) {
      if (item['text'].toString().contains('https://chat.codelocal.cloud')) {
        item['text'] = 'Chốt bản thiết kế sáng mai nhé!';
        item['attachments'] = <Json>[];
      }
    }
  }
  String qaImage(String name) =>
      Uri.base.resolve('assets/qa_assets/$name.png').toString();
  api.session = {
    'user': {...api.user, 'avatarUrl': qaImage('avatar')},
  };
  api.profile['bio'] =
      'Thiết kế sản phẩm, cà phê và những cuộc trò chuyện tử tế.';
  api.profile['city'] = 'Hà Nội';
  api.profile.addAll({
    'hasShop': true,
    'verified': true,
    'shopRating': 4.9,
    'shopReviewCount': 38,
  });
  final now = DateTime.now();
  for (final entry in [
    ('today', ''),
    ('coffee', 'Cà phê'),
    ('city', 'Sài Gòn'),
    ('design', 'UI Craft'),
  ]) {
    api.stories.add({
      'id': ++api.serial,
      'author': 'minhanh',
      'createdAt': now.subtract(const Duration(hours: 2)).toIso8601String(),
      'expiresAt':
          (entry.$2.isEmpty
                  ? now.add(const Duration(hours: 22))
                  : now.subtract(const Duration(days: 1)))
              .toIso8601String(),
      if (entry.$2.isNotEmpty) 'title': entry.$2,
      'attachment': {
        'kind': 'image',
        'name': entry.$1,
        'url': qaImage(entry.$1),
      },
    });
  }
  api.posts.insert(0, {
    'id': ++api.serial,
    'author': 'minhanh',
    'authorDisplayName': 'Minh Anh',
    'content':
        'Có những ngày chỉ cần một góc yên, ly cà phê ấm và một bản thiết kế thật rõ ràng.',
    'likes': 12,
    'liked': false,
    'comments': <Json>[],
    'attachments': [
      {'kind': 'image', 'name': 'coffee.png', 'url': qaImage('coffee')},
    ],
    'createdAt': now.toIso8601String(),
  });
  api.posts.last['saved'] = true;
  api.previewSession = Map<String, dynamic>.of(api.session!);
  if (!signedIn) api.session = null;
  return api;
}

/// Only the loopback debug entrypoint uses these fictional shop fixtures.
class _QaProfileApi extends DemoApi {
  late final Json previewSession;
  Json? _pendingRegistration;
  bool _otpPending = false;
  @override
  Future<void> authenticate(Json value) async {
    // QA session is memory-only. Never write to the production secure store.
    session = value;
    generation++;
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/login') {
      if (body?['email'] != 'qa@soco.local' ||
          body?['password'] != 'qa-local-preview') {
        throw const ApiError('Invalid QA credentials.', 401);
      }
      return previewSession;
    }
    if (method == 'POST' &&
        (path == '/api/auth/email/start' ||
            path == '/api/auth/register/start' ||
            path == '/api/auth/email/resend')) {
      if (path.endsWith('/resend')) {
        if (!_otpPending || body?['token'] != 'qa-local-otp') {
          throw const ApiError('Invalid QA challenge.', 400);
        }
      } else {
        final email = body?['email']?.toString() ?? '';
        if (path.endsWith('/register/start')) {
          if (!email.endsWith('@soco.local') ||
              (body?['username']?.toString() ?? '').isEmpty ||
              (body?['displayName']?.toString() ?? '').isEmpty) {
            throw const ApiError('Use a local QA registration email.', 400);
          }
          _pendingRegistration = {
            'email': email,
            'username': body!['username'],
            'displayName': body['displayName'],
          };
        } else {
          if (email != 'qa@soco.local') {
            throw const ApiError('Use the local QA email.', 400);
          }
          _pendingRegistration = null;
        }
        _otpPending = true;
      }
      return {
        'verificationToken': 'qa-local-otp',
        'emailMasked': 'q***@soco.local',
        'expiresInSeconds': 300,
        'resendAfterSeconds': 30,
      };
    }
    if (method == 'POST' && path == '/api/auth/email/verify') {
      if (!_otpPending ||
          body?['token'] != 'qa-local-otp' ||
          body?['code'] != '123456') {
        throw const ApiError('Invalid QA code.', 400);
      }
      _otpPending = false;
      final registration = _pendingRegistration;
      _pendingRegistration = null;
      if (registration != null) {
        profile.addAll(registration);
        return {
          ...previewSession,
          'user': {...object(previewSession['user']), ...registration},
        };
      }
      return previewSession;
    }
    if (method == 'GET' &&
        (path == '/api/marketplace/cart' ||
            path == '/api/marketplace/orders')) {
      return path.endsWith('/cart')
          ? {'items': <Json>[]}
          : {'orders': <Json>[]};
    }
    if (method == 'GET' &&
        (path == '/api/marketplace/products/mine' ||
            path == '/api/marketplace/products')) {
      return {
        'products': <Json>[
          {
            'id': 901,
            'title': 'Bộ sổ tay thiết kế',
            'priceAmount': 159000,
            'priceUnit': 'VND',
            'status': 'published',
          },
          {
            'id': 902,
            'title': 'Túi canvas',
            'priceAmount': 249000,
            'priceUnit': 'VND',
            'status': 'published',
          },
        ],
      };
    }
    return super.request(method, path, body);
  }
}
