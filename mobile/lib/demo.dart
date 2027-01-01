import 'dart:convert';
import 'dart:typed_data';

import 'api.dart';
import 'features/chat/data/chat_records_demo.dart';
import 'features/chat/models/message_reaction.dart';
import 'features/profile/data/travel_badge_demo.dart';

class DemoApi extends Api {
  DemoApi() {
    session = {
      'user': {
        'id': 1,
        'username': 'minhanh',
        'displayName': 'Minh Anh',
        'email': 'demo@soco.local',
      },
    };
  }
  @override
  bool get isDemo => true;
  int serial = 100;
  bool _draftPublished = false;
  bool _sellerOrderConfirmed = false;
  bool _sellerOrderShipped = false;
  Json get _demoSellerOrder => {
    'id': 2048,
    'buyerName': 'Kenji Sato',
    'buyerUsername': 'kenjisato',
    'status': _sellerOrderConfirmed ? 'confirmed' : 'pending_confirmation',
    'items': [
      {'title': 'MacBook Air M2 16GB', 'quantity': 1},
    ],
  };
  final _travelBadges = TravelBadgeDemo();
  late final _chatRecords = ChatRecordsDemo(
    messages: () => messages,
    rooms: rooms,
    groupMembers: () => groupMembers,
    currentUser: () => user,
    nextId: () => ++serial,
  );
  final Json preferences = {
    'targetLanguage': 'vi',
    'autoTranslate': true,
    'appLocale': 'vi',
  };
  final List<Json> people = [
    {
      'id': 2,
      'username': 'linhnguyen',
      'displayName': 'Linh Nguyễn',
      'online': true,
    },
    {
      'id': 3,
      'username': 'alexchen',
      'displayName': 'Alex Chen',
      'online': true,
    },
    {
      'id': 4,
      'username': 'hoangnam',
      'displayName': 'Hoàng Nam',
      'online': false,
    },
    {'id': 5, 'username': 'thao', 'displayName': 'Phương Thảo', 'online': true},
  ];
  late final List<Json> friends = [
    {...people[0], 'status': 'accepted'},
    {...people[1], 'status': 'accepted'},
    {...people[3], 'status': 'pending', 'direction': 'incoming'},
  ];
  final List<Json> rooms = [
    {
      'id': 1,
      'type': 'group',
      'name': 'Sovo Design Team',
      'memberCount': 4,
      'unreadCount': 0,
      'online': true,
      'lastMessage': 'Chốt bản demo sáng mai nhé!',
      'hasTopics': true,
      'lastMessageTopic': 'Thiết kế UI',
      'lastMessageSender': 'Linh Nguyễn',
      'lastMessageSenderId': 2,
      'lastMessageAt': '2026-10-15T14:00:00+07:00',
    },
    {
      'id': 2,
      'type': 'direct',
      'name': 'Linh Nguyễn',
      'otherUserId': 2,
      'memberCount': 2,
      'unreadCount': 2,
      'online': true,
      'lastMessage': 'Mình vừa cập nhật bảng màu mới.',
      'lastMessageSender': 'Linh Nguyễn',
      'lastMessageSenderId': 2,
      'lastMessageAt': '2026-10-15T14:00:00+07:00',
    },
    {
      'id': 3,
      'type': 'direct',
      'name': 'Alex Chen',
      'otherUserId': 3,
      'memberCount': 2,
      'unreadCount': 0,
      'online': true,
      'lastMessage': 'See you tomorrow!',
      'lastMessageSender': 'Alex Chen',
      'lastMessageSenderId': 3,
      'lastMessageAt': '2026-10-15T14:00:00+07:00',
    },
  ];
  final Map<int, Json> contactMetadata = {
    2: {'id': 2, 'nickname': '', 'note': '', 'favorite': false},
    3: {'id': 3, 'nickname': '', 'note': '', 'favorite': false},
  };
  final List<Json> userReports = [];
  Json? profileNote;
  bool nearbyEnabled = false;
  final Map<int, Json> notificationSettings = {};
  final Set<int> pinnedMessageIds = {};
  final Map<int, List<Json>> scheduledChats = {};
  final Map<int, List<Json>> groupActivities = {};
  final Map<int, List<Json>> groupActivityEvents = {};
  final List<String> messageSearchRequests = [];
  final Map<int, List<Json>> channels = {
    1: [
      {
        'id': 0,
        'name': 'Thảo luận chung',
        'description': 'Kênh chính của nhóm',
      },
      {'id': 5, 'name': 'Thiết kế UI', 'description': 'Cập nhật giao diện'},
    ],
  };
  late final Map<int, List<Json>> groupMembers = {
    1: [
      {
        'id': 1,
        'username': 'minhanh',
        'displayName': 'Minh Anh',
        'role': 'owner',
        'online': true,
      },
      for (final person in people.take(3)) {...person, 'role': 'member'},
    ],
  };
  late final Map<int, List<Json>> messages = {
    1: [
      message(
        10,
        1,
        2,
        'Linh Nguyễn',
        'Chào mọi người! Giao diện mới lên rồi.',
      ),
      message(
        11,
        1,
        3,
        'Alex Chen',
        'The new design looks great. Ready for tomorrow?',
        translation: 'Thiết kế mới rất đẹp. Sẵn sàng cho ngày mai chưa?',
      ),
      message(
        12,
        1,
        1,
        'Minh Anh',
        'Sẵn sàng! Chat, Feed và hồ sơ dùng được trên mọi màn hình.',
      ),
      message(
          13,
          1,
          2,
          'Linh Nguyễn',
          'Chốt bản demo sáng mai nhé! https://chat.codelocal.cloud',
        )
        ..['attachments'] = [
          {
            'kind': 'file',
            'name': 'Sovo-demo-checklist.pdf',
            'contentType': 'application/pdf',
            'sizeBytes': 284000,
            'url': 'https://chat.codelocal.cloud',
          },
        ],
    ],
    2: [message(20, 2, 2, 'Linh Nguyễn', 'Mình vừa cập nhật bảng màu mới.')],
    3: [
      message(
        30,
        3,
        3,
        'Alex Chen',
        'See you tomorrow!',
        translation: 'Hẹn gặp bạn ngày mai!',
      ),
    ],
  };
  late final List<Json> postMentions = [
    {
      'id': 60,
      'postId': 1,
      'kind': 'mention',
      'author': 'linhnguyen',
      'authorDisplayName': 'Linh Nguyễn',
      'createdAt': DateTime.now()
          .subtract(const Duration(minutes: 18))
          .toIso8601String(),
      'readAt': null,
    },
  ];
  late final List<Json> posts = [
    {
      'id': 1,
      'author': 'Linh Nguyễn',
      'content':
          'Một góc làm việc, một ý tưởng mới.\nHẹn cả nhóm ở buổi demo Sovo sáng mai!',
      'likes': 24,
      'liked': false,
      'comments': [
        {
          'id': 1,
          'author': 'Alex Chen',
          'content': 'Looking forward to it!',
          'parentId': null,
          'createdAt': DateTime.now()
              .subtract(const Duration(minutes: 24))
              .toIso8601String(),
        },
      ],
      'attachments': [
        {
          'kind': 'image',
          'name': 'Studio',
          'url':
              'https://images.unsplash.com/photo-1497366754035-f200968a6e72?w=1200&q=85',
        },
      ],
      'createdAt': DateTime.now()
          .subtract(const Duration(minutes: 32))
          .toIso8601String(),
    },
    {
      'id': 2,
      'author': 'Alex Chen',
      'content':
          'Different languages. One conversation.\nThật vui khi cả nhóm kết nối dễ dàng hơn mỗi ngày.',
      'likes': 12,
      'liked': true,
      'comments': [],
      'attachments': [],
      'createdAt': DateTime.now()
          .subtract(const Duration(hours: 2))
          .toIso8601String(),
    },
  ];
  late final List<Json> stories = [
    {
      'id': 1,
      'author': 'Linh Nguyễn',
      'attachment': {
        'kind': 'image',
        'name': 'Một ngày mới',
        'url':
            'https://images.unsplash.com/photo-1470770841072-f978cf4d019e?w=900&q=85',
      },
      'createdAt': DateTime.now()
          .subtract(const Duration(hours: 4))
          .toIso8601String(),
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 20))
          .toIso8601String(),
    },
    {
      'id': 901,
      'author': 'minhanh',
      'title': 'Tokyo',
      'text': 'Chiều hoàng hôn ở Shibuya.',
      'attachment': {
        'kind': 'image',
        'name': 'Shibuya sunset',
        'url':
            'https://images.unsplash.com/photo-1540959733332-eab4deabeeaf?w=900&q=85',
      },
      'createdAt': DateTime.now()
          .subtract(const Duration(days: 5))
          .toIso8601String(),
      'expiresAt': DateTime.now()
          .subtract(const Duration(days: 4))
          .toIso8601String(),
    },
    {
      'id': 902,
      'author': 'minhanh',
      'title': 'Đà Lạt',
      'text': 'Sáng se lạnh, cà phê nóng giữa đồi thông.',
      'background': 'indigo',
      'createdAt': DateTime.now()
          .subtract(const Duration(days: 10))
          .toIso8601String(),
      'expiresAt': DateTime.now()
          .subtract(const Duration(days: 9))
          .toIso8601String(),
    },
  ];
  Json privacy = {
    'searchableByUsername': true,
    'searchableByName': true,
    'searchableByEmail': false,
    'allowFriendRequests': true,
    'showOnlineStatus': true,
    'whoCanMessage': 'friends',
  };
  bool twoFactorEnabled = false;
  Json profile = {
    'username': 'minhanh',
    'displayName': 'Minh Anh',
    'avatarSet': false,
    'coverSet': false,
  };

  Json message(
    int id,
    int room,
    int sender,
    String name,
    String text, {
    String? translation,
  }) => {
    'id': id,
    'conversationId': room,
    'senderId': sender,
    'sender': name,
    'text': text,
    'attachments': <Json>[],
    'reactions': <Json>[],
    'readByUserIds': [1, 2],
    'translatedText': translation,
    if (translation != null) 'translationLanguage': 'vi',
    'createdAt': DateTime.now()
        .subtract(Duration(minutes: 20 - id % 10))
        .toIso8601String(),
  };

  @override
  Stream<void> events() => const Stream.empty();
  @override
  Future<void> restore() async {}
  @override
  Future<void> logout() async {
    session = null;
    generation++;
  }

  @override
  Future<void> updateUser(Json profile) async {
    session = {
      'user': {...user, ...profile},
    };
  }

  @override
  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) async => {
    'kind': contentType.split('/').first,
    'name': name,
    'contentType': contentType,
    'sizeBytes': bytes.length,
    'url': 'data:$contentType;base64,${base64Encode(bytes)}',
  };

  static const _publicCommunityFixtures = <Json>[
    {
      'id': 8101,
      'name': 'Design Studio',
      'description': 'A demo group for sharing design work.',
      'visibility': 'public',
      'topic': 'Design',
      'memberCount': 24,
      'joinMode': 'open',
    },
    {
      'id': 8102,
      'name': 'Weekend Explorers',
      'description': 'A demo group for discovering new places.',
      'visibility': 'public',
      'topic': 'Travel',
      'memberCount': 18,
      'joinMode': 'approval',
    },
  ];
  final _communityJoins = <int, String>{};

  Object? _demoPublicCommunities(String method, Uri uri, List<String> parts) {
    if (parts.length != 3 && parts.length != 4) return null;
    if (parts[0] != 'api' || parts[1] != 'groups') return null;
    if (method == 'GET' && parts.length == 3 && parts[2] == 'public') {
      final filter = (uri.queryParameters['q'] ?? '').trim().toLowerCase();
      final limit = (int.tryParse(uri.queryParameters['limit'] ?? '') ?? 30)
          .clamp(1, 100);
      return _publicCommunityFixtures
          .where(
            (row) =>
                !_communityJoins.containsKey(row['id']) &&
                "${row['name']} ${row['topic']} ${row['description']}"
                    .toLowerCase()
                    .contains(filter),
          )
          .take(limit)
          .map(Json.of)
          .toList();
    }
    if (method != 'POST' || parts.length != 4 || parts[3] != 'join') {
      return null;
    }
    final id = int.tryParse(parts[2]);
    for (final row in _publicCommunityFixtures) {
      if (row['id'] != id || id == null) continue;
      return {
        'status': _communityJoins.putIfAbsent(
          id,
          () => row['joinMode'] == 'approval' ? 'pending' : 'member',
        ),
      };
    }
    throw const ApiError('Demo community not found.', 404);
  }

  final Map<int, int> _cart = {};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/conversations/unread') {
      return {
        'unreadCount': rooms.fold<int>(
          0,
          (sum, room) => sum + ((room['unreadCount'] as num?)?.toInt() ?? 0),
        ),
      };
    }
    if (path == '/api/translate') {
      return {
        'translatedText':
            'Bản dịch minh họa. Đăng nhập để dịch AI thật: ${body?['text']}',
      };
    }
    // Membership/group prefetch is instantaneous in demo mode so that
    // unawaited refreshes cannot leave fake timers after a widget is removed.
    if (!path.startsWith('/api/conversations?type=group&') &&
        !path.startsWith('/api/conversations?type=direct&') &&
        path != '/api/conversations?limit=100' &&
        !path.endsWith('/read') &&
        !path.endsWith('/channel-read')) {
      await Future<void>.delayed(const Duration(milliseconds: 160));
    }
    final uri = Uri.parse(path);
    final parts = uri.path.split('/').where((s) => s.isNotEmpty).toList();
    final travel = _travelBadges.handle(
      method,
      path,
      body ?? {},
      '${user['username']}',
    );
    if (travel != null) return travel;
    final publicCommunities = _demoPublicCommunities(method, uri, parts);
    if (publicCommunities != null) return publicCommunities;
    final data = body ?? {};
    if (path == '/api/auth/me') return user;
    if (path == '/api/users/suggestions') {
      return [
        for (final (i, p) in const [
          ('mai.anh', 'Mai Anh'),
          ('linh.nguyen', 'Linh Nguyễn'),
          ('saigon.design', 'Saigon Design'),
          ('thanh.nguyen', 'Thảo Nguyên'),
        ].indexed)
          {
            'id': 20 + i,
            'username': p.$1,
            'displayName': p.$2,
            'online': i.isEven,
          },
      ];
    }
    if (path.startsWith('/api/feed/topics')) {
      return {
        'items': [
          for (final (name, posts) in const [
            ('ThiếtKếSảnPhẩm', 3400),
            ('QuánCàPhêYênTĩnh', 1800),
            ('WorkshopSàiGòn', 920),
          ])
            {
              'key': name.toLowerCase(),
              'name': name,
              'postCount': posts,
              'authorCount': posts ~/ 9,
            },
        ],
        'hasMore': false,
      };
    }
    if (path.startsWith('/api/chat/search')) {
      final q = (uri.queryParameters['q'] ?? '').toLowerCase();
      return {
        'contacts': [
          for (final room in rooms)
            if ('${room['name']}'.toLowerCase().contains(q))
              {'id': room['id'], 'name': room['name'], 'conversation': room},
        ],
        'messages': <Json>[],
        'files': <Json>[],
      };
    }
    if (path.startsWith('/api/users/search')) {
      final q = (uri.queryParameters['q'] ?? '').toLowerCase();
      return [
        for (final person in people)
          if (person['id'] != user['id'] &&
              '${person['displayName']}${person['username']}'
                  .toLowerCase()
                  .contains(q))
            person,
      ];
    }
    if (path == '/api/marketplace/products' && method == 'GET') {
      return {
        'products': [
          for (final (i, item) in const [
            ('MacBook Air M2 16GB Fullbox', 18500000, 'Alex Trần'),
            ('Máy pha cà phê Espresso Mini', 2450000, 'Maya Chen'),
            ('Sổ tay Planner thiết kế UI/UX', 320000, 'Linh Nguyễn'),
            ('Ly gốm Latte thủ công Sài Gòn', 190000, 'Minh Anh'),
            ('Bộ ảnh khung gỗ Decor góc làm việc', 480000, 'Saigon Design'),
            ('Đèn bàn ánh vàng cổ điển', 650000, 'Tuấn Khải'),
          ].indexed)
            {
              'id': i + 1,
              'title': item.$1,
              'description': 'Hàng demo',
              'priceAmount': item.$2,
              'priceUnit': 'VND',
              'sellerName': item.$3,
              'sellerId': 10 + i,
              'stock': 3,
              'category': 'Công nghệ',
              'variant': i == 0 ? 'Màu: Xám · 16GB' : null,
            },
        ],
      };
    }
    if (path.startsWith('/api/marketplace/cart/')) {
      final id = int.tryParse(path.split('/').last);
      if (id != null) {
        if (method == 'DELETE') {
          _cart.remove(id);
        } else {
          _cart[id] = (body?['quantity'] as num?)?.toInt() ?? 1;
        }
      }
      return <String, dynamic>{};
    }
    if (path == '/api/marketplace/cart' ||
        path == '/api/marketplace/cart?limit=200&versioned=1') {
      final all = object(await request('GET', '/api/marketplace/products'));
      return {
        'items': [
          for (final p in objects(all['products']))
            if (_cart.containsKey((p['id'] as num).toInt()))
              {...p, 'quantity': _cart[(p['id'] as num).toInt()]},
        ],
      };
    }
    if (path ==
        '/api/marketplace/orders/seller?status=pending_confirmation&limit=50') {
      return {
        'orders': [if (!_sellerOrderConfirmed) _demoSellerOrder],
      };
    }
    if (path == '/api/marketplace/orders/seller?status=confirmed&limit=50') {
      return {
        'orders': [
          if (_sellerOrderConfirmed && !_sellerOrderShipped) _demoSellerOrder,
        ],
      };
    }
    if (path == '/api/marketplace/orders/seller?before=2049&limit=1' ||
        path ==
            '/api/marketplace/orders/seller?before=2049&limit=1&status=pending_confirmation') {
      return {
        'orders': [
          if (!_sellerOrderShipped &&
              (!_sellerOrderConfirmed ||
                  !path.contains('pending_confirmation')))
            _demoSellerOrder,
        ],
      };
    }
    if (method == 'PUT' && path == '/api/marketplace/orders/2048/status') {
      if (body?['status'] == 'shipping') {
        _sellerOrderShipped = true;
      } else {
        _sellerOrderConfirmed = true;
      }
      return {'status': body?['status']};
    }
    if (path == '/api/marketplace/orders') {
      return {
        'orders': [
          {
            'id': 2045,
            'title': 'MacBook Air M2 16GB Fullbox',
            'quantity': 1,
            'amountTotal': 18500000,
            'priceUnit': 'VND',
            'status': 'pending',
            'sellerName': 'Alex Trần',
            'sellerId': 10,
          },
          {
            'id': 2041,
            'title': 'Máy pha cà phê Espresso Mini',
            'quantity': 1,
            'amountTotal': 2450000,
            'priceUnit': 'VND',
            'status': 'shipping',
            'sellerName': 'Mayo Chen',
            'sellerId': 11,
          },
          {
            'id': 2022,
            'title': 'Sổ tay Planner thiết kế UI/UX',
            'quantity': 2,
            'amountTotal': 640000,
            'priceUnit': 'VND',
            'status': 'completed',
            'sellerName': 'Linh Nguyễn',
            'sellerId': 2,
          },
        ],
      };
    }
    if (path == '/api/marketplace/products/2/publish') {
      _draftPublished = true;
      return {'id': 2, 'status': 'published'};
    }
    if (path == '/api/marketplace/products/mine') {
      return {
        'products': [
          {
            'id': 1,
            'title': 'MacBook Air M2 16GB',
            'priceAmount': 18500000,
            'priceUnit': 'VND',
            'stock': 1,
            'status': 'published',
          },
          {
            'id': 2,
            'title': 'Máy pha cà phê Mini',
            'priceAmount': 2450000,
            'priceUnit': 'VND',
            'stock': 2,
            'status': _draftPublished ? 'published' : 'draft',
          },
        ],
      };
    }
    if (path == '/api/auth/sessions/list') {
      return [
        {
          'id': 'a',
          'userAgent': 'iPhone 16 Pro · Mobile App',
          'lastSeenAt': DateTime.now().toIso8601String(),
          'current': true,
        },
        {
          'id': 'b',
          'userAgent': 'MacBook Pro · Electron Desktop',
          'lastSeenAt': DateTime.now().toIso8601String(),
          'current': false,
        },
        {
          'id': 'c',
          'userAgent': 'Chrome PWA · Windows',
          'lastSeenAt': DateTime.now().toIso8601String(),
          'current': false,
        },
      ];
    }
    if (path.startsWith('/api/auth/sessions/')) return <String, dynamic>{};
    if (path == '/api/auth/password' && method == 'GET') {
      return {'hasPassword': true, 'changedAt': '2026-10-02T08:00:00Z'};
    }
    if (path == '/api/auth/2fa/setup') {
      return {
        'secret': 'JBSWY3DPEHPK3PXP',
        'otpauthUrl': 'otpauth://totp/Sovo:demo?secret=JBSWY3DPEHPK3PXP',
      };
    }
    if (path.startsWith('/api/auth/2fa')) {
      if (path.endsWith('/enable')) twoFactorEnabled = true;
      if (path.endsWith('/disable')) twoFactorEnabled = false;
      return {
        'enabled': twoFactorEnabled,
        'recoveryCodesRemaining': twoFactorEnabled ? 10 : 0,
        if (path.endsWith('/enable') || path.endsWith('/recovery-codes'))
          'recoveryCodes': [for (var i = 0; i < 10; i++) 'demo-code-$i'],
      };
    }
    if (path == '/api/conversation-categories' && method == 'GET') {
      return [
        {'id': 1, 'name': 'Công việc', 'color': 'indigo'},
        {'id': 2, 'name': 'Gia đình', 'color': 'green'},
      ];
    }
    if (path == '/api/calls/translation/languages') {
      return {
        'languages': ['vi', 'en', 'ja', 'ko', 'zh'],
      };
    }
    if (parts.length >= 2 && parts[1] == 'contacts') {
      if (method == 'GET' && parts.length == 2) {
        return contactMetadata.values.toList();
      }
      if (method == 'PUT' && parts.length == 3) {
        final id = int.parse(parts[2]);
        return contactMetadata[id] = {'id': id, ...data};
      }
    }
    if (path == '/api/users/blocked' && method == 'GET') {
      return friends
          .where((friend) => friend['blockedByMe'] == true)
          .map((friend) => {...friend})
          .toList();
    }
    if (parts.length == 4 && parts[1] == 'users' && parts[3] == 'block') {
      final id = int.parse(parts[2]);
      final blocked = method == 'POST';
      for (final friend in friends) {
        if (friend['id'] == id) friend['blockedByMe'] = blocked;
      }
      return {'blocked': blocked};
    }
    if (parts.length == 4 &&
        parts[1] == 'users' &&
        parts[3] == 'report' &&
        method == 'POST') {
      userReports.add({'id': int.parse(parts[2]), ...data});
      return {'ok': true};
    }
    if (path == '/api/preferences') {
      if (method == 'PUT') preferences.addAll(data);
      return {...preferences};
    }
    if (path == '/api/privacy') {
      if (method == 'PUT') privacy.addAll(data);
      return {...privacy};
    }
    if (path == '/api/profile/note') {
      if (method == 'POST') {
        final now = DateTime.now();
        profileNote = {
          ...data,
          'version': now.toIso8601String(),
          'createdAt': now.toIso8601String(),
          'expiresAt': now.add(const Duration(hours: 24)).toIso8601String(),
        };
      } else if (method == 'DELETE') {
        profileNote = null;
      }
      return {'note': profileNote};
    }
    if (path == '/api/profile') {
      if (method == 'PUT') profile.addAll(data);
      return {...profile};
    }
    if (path == '/api/profile/media') {
      profile['${data['kind']}Set'] = true;
      profile['${data['kind']}Url'] = object(data['attachment'])['url'];
      return {...profile};
    }
    if (parts[1] == 'conversations') {
      final record = _chatRecords.handle(method, uri, data);
      if (record != null) return record.value;
      if (parts.length == 2) {
        final archived = uri.queryParameters['archived'] == 'true';
        final only = uri.queryParameters['id'];
        final type = uri.queryParameters['type'];
        final matching = rooms
            .where(
              (room) =>
                  (only != null
                      ? '${room['id']}' == only
                      : (room['archived'] == true) == archived) &&
                  (type == null || room['type'] == type) &&
                  (uri.queryParameters['unread'] != 'true' ||
                      ((room['unreadCount'] as num?) ?? 0) > 0 ||
                      room['manualUnread'] == true),
            )
            .toList();
        final offset = int.tryParse(uri.queryParameters['offset'] ?? '0') ?? 0;
        final limit =
            int.tryParse(uri.queryParameters['limit'] ?? '') ?? matching.length;
        return matching
            .skip(offset)
            .take(limit)
            .map(
              (room) => {
                ...room,
                if (room['type'] == 'group')
                  'hasTopics': (channels[room['id']] ?? const <Json>[]).any(
                    (item) => item['id'] != 0,
                  ),
                if (room['type'] == 'group')
                  'topicNames': (channels[room['id']] ?? const <Json>[])
                      .where((item) => item['id'] != 0)
                      .map((item) => item['name'].toString())
                      .toList(),
              },
            )
            .toList();
      }
      if (parts[2] == 'groups' || parts[2] == 'direct') {
        final group = parts[2] == 'groups';
        if (!group) {
          final username = data['username']?.toString().toLowerCase() ?? '';
          final person = people.firstWhere(
            (item) => item['username'].toString().toLowerCase() == username,
            orElse: () => {
              'id': ++serial,
              'username': username,
              'displayName': username,
              'online': false,
            },
          );
          final existing = rooms.where(
            (item) =>
                item['type'] == 'direct' && item['otherUserId'] == person['id'],
          );
          if (existing.isNotEmpty) return existing.first;
          final room = {
            'id': ++serial,
            'type': 'direct',
            'name': person['displayName'],
            'otherUserId': person['id'],
            'memberCount': 2,
            'unreadCount': 0,
            'lastMessage': '',
            'online': person['online'] == true,
          };
          rooms.insert(0, room);
          messages[room['id'] as int] = [];
          return room;
        }
        final usernames = (data['usernames'] as List).cast<String>();
        final room = {
          'id': ++serial,
          'type': 'group',
          'hasTopics': false,
          'name': data['name'],
          'memberCount': usernames.length + 1,
          'unreadCount': 0,
          'lastMessage': '',
          'online': true,
        };
        rooms.insert(0, room);
        messages[serial] = [];
        groupMembers[serial] = [
          {
            'id': 1,
            'username': 'minhanh',
            'displayName': 'Minh Anh',
            'role': 'owner',
            'online': true,
          },
          for (final username in usernames)
            {
              ...people.firstWhere((person) => person['username'] == username),
              'role': 'member',
            },
        ];
        return room;
      }
      final id = int.parse(parts[2]);
      final room = rooms.firstWhere((r) => r['id'] == id);
      if (parts.length == 3 && method == 'PATCH') {
        room.addAll(data);
        return room;
      }
      if (parts[3] == 'category' && method == 'PUT') {
        room['categoryId'] = data['categoryId'];
        return {'conversationId': id, 'categoryId': room['categoryId']};
      }
      if (parts[3] == 'notification-settings') {
        final settings = notificationSettings.putIfAbsent(
          id,
          () => {
            'messageNotifications': room['muted'] != true,
            'mentionNotifications': true,
          },
        );
        if (method == 'PUT') {
          settings.addAll(data);
          room['muted'] = room['type'] == 'group'
              ? settings['messageNotifications'] != true
              : settings['messageNotifications'] != true &&
                    settings['mentionNotifications'] != true;
        }
        return {...settings};
      }
      if ((parts[3] == 'avatar' && parts.length == 4) ||
          (parts[3] == 'channels' &&
              parts.length == 6 &&
              parts[5] == 'avatar')) {
        final channelId = parts.length == 6 ? int.tryParse(parts[4]) : 0;
        final target = channelId == 0
            ? room
            : channels[id]
                  ?.where((item) => item['id'] == channelId)
                  .firstOrNull;
        if (target == null) throw const ApiError('Không tìm thấy kênh.');
        if (method == 'GET') return {'canUpdateAvatar': true};
        if (method == 'PUT') {
          final attachment = data['attachment'];
          final url = attachment is Map
              ? attachment['url']?.toString() ?? ''
              : '';
          target['avatarUrl'] = url;
          return {
            'conversationId': id,
            if (channelId != 0) 'channelId': channelId,
            'avatarUrl': url,
            'avatarSet': url.isNotEmpty,
          };
        }
      }
      if (parts[3] == 'channels') {
        final list = channels.putIfAbsent(
          id,
          () => [
            {
              'id': 0,
              'name': 'Thảo luận chung',
              'description': 'Kênh chính của nhóm',
              'unreadCount': 0,
            },
          ],
        );
        if (method == 'POST' && parts.length == 4) {
          final created = <String, dynamic>{
            'id': ++serial,
            'conversationId': id,
            'name': data['name'],
            'description': data['description'] ?? '',
            'unreadCount': 0,
          };
          list.add(created);
          room['hasTopics'] = true;
          return created;
        }
        if (parts.length == 5) {
          final topicId = int.tryParse(parts[4]);
          final topic = list.where((item) => item['id'] == topicId).firstOrNull;
          if (topic != null && topicId != 0) {
            if (method == 'DELETE') {
              list.remove(topic);
              room['hasTopics'] = list.any((item) => item['id'] != 0);
              return topic;
            }
            if (method == 'PATCH' || method == 'PUT') {
              topic.addAll(data);
              return topic;
            }
          }
        }
        return list.map((channel) {
          if (channel.containsKey('lastMessage')) return {...channel};
          final channelId = (channel['id'] as num?)?.toInt() ?? 0;
          final history =
              (messages[id] ?? <Json>[])
                  .where(
                    (m) =>
                        ((m['channelId'] as num?)?.toInt() ?? 0) == channelId,
                  )
                  .toList()
                ..sort((a, b) => (b['id'] as num).compareTo(a['id'] as num));
          final latest = history.firstOrNull;
          if (latest == null) return {...channel};
          return {
            ...channel,
            'lastMessage': latest['text'] ?? '',
            'lastMessageAt': latest['createdAt'],
            'lastMessageSender': latest['sender'],
            'lastMessageSenderId': latest['senderId'],
          };
        }).toList();
      }
      if (parts[3] == 'pins') {
        return [
          for (final item in messages[id] ?? <Json>[])
            if (pinnedMessageIds.contains(item['id']))
              {'message': item, 'pinnedAt': DateTime.now().toIso8601String()},
        ];
      }
      if (parts[3] == 'pin') {
        if (method == 'PUT') {
          room['pinnedAt'] = DateTime.now().toIso8601String();
        } else if (method == 'DELETE') {
          room.remove('pinnedAt');
        }
        return {...room};
      }
      if (parts[3] == 'channel-read') {
        final channel = (data['channelId'] as num?)?.toInt() ?? 0;
        final selected = channels[id]
            ?.where((item) => item['id'] == channel)
            .firstOrNull;
        final count =
            (selected?['unreadCount'] as num?)?.toInt() ??
            (channel == 0 && room['hasTopics'] != true
                ? (room['unreadCount'] as num?)?.toInt() ?? 0
                : 0);
        if (selected != null) selected['unreadCount'] = 0;
        room['unreadCount'] =
            ((room['unreadCount'] as num?)?.toInt() ?? 0) - count;
        if ((room['unreadCount'] as num) < 0) room['unreadCount'] = 0;
        room['manualUnread'] = false;
        return {};
      }
      if (parts[3] == 'read') {
        room['unreadCount'] = 0;
        room['manualUnread'] = false;
        return {};
      }
      if (parts[3] == 'members') {
        final members = groupMembers.putIfAbsent(id, () => []);
        if (parts.length == 4 && method == 'GET') return members;
        if (parts.length == 4 && method == 'POST') {
          final usernames = (data['usernames'] as List).cast<String>();
          for (final username in usernames) {
            if (members.any((item) => item['username'] == username)) continue;
            members.add({
              ...people.firstWhere((person) => person['username'] == username),
              'role': 'member',
            });
          }
          room['memberCount'] = members.length;
          return members;
        }
        final memberId = int.parse(parts[4]);
        final member = members.firstWhere((item) => item['id'] == memberId);
        if (method == 'PATCH') {
          if (data['role'] == 'owner') {
            for (final item in members.where(
              (item) => item['role'] == 'owner',
            )) {
              item['role'] = 'admin';
            }
          }
          member['role'] = data['role'];
        } else if (method == 'DELETE') {
          members.remove(member);
          room['memberCount'] = members.length;
          if (memberId == user['id']) {
            rooms.remove(room);
            messages.remove(id);
            groupMembers.remove(id);
          }
        }
        return members;
      }
      if (parts[3] == 'shared') {
        final kind = uri.queryParameters['kind'] ?? 'media';
        final link = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);
        return {
          'items': messages[id]!.where((message) {
            if (kind == 'links') {
              return link.hasMatch(message['text']?.toString() ?? '');
            }
            return objects(message['attachments']).any((attachment) {
              final attachmentKind = attachment['kind'];
              return kind == 'media'
                  ? attachmentKind == 'image' || attachmentKind == 'video'
                  : attachmentKind == 'file' || attachmentKind == 'audio';
            });
          }).toList(),
        };
      }
      if (parts[3] == 'scheduled-messages') {
        final queue = scheduledChats.putIfAbsent(id, () => []);
        if (parts.length == 4) {
          if (method == 'GET') return queue.map((row) => {...row}).toList();
          if (method == 'POST') {
            final existing = queue
                .where((row) => row['clientId'] == data['clientId'])
                .firstOrNull;
            if (existing != null) return {...existing};
            final row = {'id': ++serial, ...data, 'state': 'pending'};
            queue.add(row);
            return {...row};
          }
        } else {
          final row = queue
              .where((item) => item['id'].toString() == parts[4])
              .firstOrNull;
          if (row == null) throw const ApiError('Không tìm thấy lịch gửi', 404);
          if (method == 'PATCH') {
            row.addAll(data);
            return {...row};
          }
          if (method == 'DELETE') {
            queue.remove(row);
            return null;
          }
        }
      }
      if (parts[3] == 'activities') {
        if (room['type'] != 'group') {
          throw const ApiError('Chỉ dùng trong nhóm', 403);
        }
        final list = groupActivities.putIfAbsent(id, () => []);
        final events = groupActivityEvents.putIfAbsent(id, () => []);
        void addEvent(Json row, String kind) {
          events.add({
            'id': ++serial,
            'activityId': row['id'],
            'kind': kind,
            'actorName': user['displayName'],
            'createdAt': DateTime.now().toIso8601String(),
          });
        }

        if (parts.length == 4) {
          if (method == 'GET') {
            return {
              'activities': list.map((item) => {...item}).toList(),
              'events': events.map((item) => {...item}).toList(),
            };
          }
          if (method == 'POST') {
            final opts = (data['options'] as List?) ?? [];
            final row = {
              'id': ++serial,
              ...data,
              'counts': List<int>.filled(opts.length, 0),
              'myVote': null,
              'createdAt': DateTime.now().toIso8601String(),
              'creatorName': user['displayName'],
              if (data['pin'] == true)
                'pinnedAt': DateTime.now().toIso8601String(),
            };
            list.insert(0, row);
            addEvent(row, 'created');
            return {...row};
          }
        } else if (parts.length == 6) {
          final row = list.firstWhere(
            (item) => item['id'].toString() == parts[4],
          );
          if (parts[5] == 'pin') {
            if (method == 'PUT') {
              row['pinnedAt'] = DateTime.now().toIso8601String();
            } else {
              row.remove('pinnedAt');
            }
          } else if (parts[5] == 'vote') {
            final counts = List<int>.from(row['counts'] as List);
            final old = row['myVote'] as int?;
            final next = data['optionIndex'] as int;
            if (old != null) counts[old]--;
            counts[next]++;
            row['counts'] = counts;
            row['myVote'] = next;
            addEvent(row, old == null ? 'voted' : 'vote_changed');
          }
          return {...row};
        }
      }
      if (parts[3] == 'messages') {
        if (method == 'POST') {
          final previous = messages[id]
              ?.where(
                (m) =>
                    data['clientId'] != null &&
                    m['clientId'] == data['clientId'],
              )
              .firstOrNull;
          if (previous != null) return {...previous};
          final m = message(
            ++serial,
            id,
            1,
            user['displayName'],
            data['text'] ?? '',
          );
          m.addAll(data);
          final source = messages.values
              .expand((items) => items)
              .where((m) => m['id'] == data['forwardSourceMessageId'])
              .firstOrNull;
          if (source != null) m['attachments'] = source['attachments'];
          final reply = messages[id]!
              .where((m) => m['id'] == data['replyToMessageId'])
              .firstOrNull;
          if (reply != null) {
            m['replyToText'] = reply['text'];
            m['replyToSender'] = reply['sender'];
          }
          messages[id]!.add(m);
          room['lastMessage'] = data['text'];
          room['lastMessageAt'] = m['createdAt'];
          if (room['type'] == 'group') {
            final topicId = (data['channelId'] as num?)?.toInt() ?? 0;
            final topicRows = channels[id] ?? const <Json>[];
            room['hasTopics'] = topicRows.any((channel) => channel['id'] != 0);
            room['lastMessageTopic'] =
                topicRows
                    .where((channel) => channel['id'] == topicId)
                    .firstOrNull?['name'] ??
                'Thảo luận chung';
          }
          room['lastMessageSender'] = user['displayName'];
          room['lastMessageSenderId'] = user['id'];
          return m;
        }
        final channelId =
            int.tryParse(uri.queryParameters['channelId'] ?? '0') ?? 0;
        final keyword =
            uri.queryParameters['search']?.trim().toLowerCase() ?? '';
        final sender =
            uri.queryParameters['sender']?.trim().toLowerCase() ?? '';
        final from = uri.queryParameters['from'] ?? '';
        final to = uri.queryParameters['to'] ?? '';
        final before = int.tryParse(uri.queryParameters['before'] ?? '');
        final after = int.tryParse(uri.queryParameters['after'] ?? '');
        final limit = int.tryParse(uri.queryParameters['limit'] ?? '');
        if (uri.queryParameters.containsKey('limit')) {
          messageSearchRequests.add(path);
        }
        final filtered = (messages[id] ?? <Json>[]).where((item) {
          if (((item['channelId'] as num?)?.toInt() ?? 0) != channelId) {
            return false;
          }
          if (keyword.isNotEmpty &&
              !(item['text']?.toString() ?? '').toLowerCase().contains(
                keyword,
              )) {
            return false;
          }
          if (sender.isNotEmpty) {
            final authorId = item['senderId'];
            final username = authorId == user['id']
                ? user['username']?.toString().toLowerCase() ?? ''
                : people
                          .where((person) => person['id'] == authorId)
                          .map(
                            (person) =>
                                person['username']?.toString().toLowerCase() ??
                                '',
                          )
                          .firstOrNull ??
                      '';
            if (username != sender &&
                (item['sender']?.toString().toLowerCase() ?? '') != sender) {
              return false;
            }
          }
          final date = DateTime.tryParse(item['createdAt']?.toString() ?? '');
          if (date == null) return from.isEmpty && to.isEmpty;
          final day =
              '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';
          if (from.isNotEmpty && day.compareTo(from) < 0) return false;
          if (to.isNotEmpty && day.compareTo(to) > 0) return false;
          if (after != null && ((item['id'] as num?)?.toInt() ?? 0) <= after) {
            return false;
          }
          if (before != null &&
              ((item['id'] as num?)?.toInt() ?? 0) >= before) {
            return false;
          }
          return true;
        }).toList();
        if (limit == null) return filtered;
        filtered.sort(
          (a, b) => ((b['id'] as num?)?.toInt() ?? 0).compareTo(
            (a['id'] as num?)?.toInt() ?? 0,
          ),
        );
        final page = (after == null
            ? filtered.take(limit).toList().reversed
            : filtered.reversed.take(limit));
        return page.map((row) => Map<String, dynamic>.from(row)).toList();
      }
    }
    if (parts[1] == 'messages') {
      final m = messages.values
          .expand((v) => v)
          .firstWhere((m) => '${m['id']}' == parts[2]);
      if (parts.length > 3 && parts[3] == 'pin') {
        if (method == 'PUT') pinnedMessageIds.add(m['id'] as int);
        if (method == 'DELETE') pinnedMessageIds.remove(m['id']);
        return {...m};
      }
      if (parts.length > 3 && parts[3] == 'reactions' && method == 'GET') {
        final emoji = uri.queryParameters['emoji'] ?? '';
        final reactions = objects(m['reactions']);
        return {
          'items': [
            for (final reaction in reactions)
              if (emoji.isEmpty || reaction['emoji'] == emoji)
                {
                  'userId': 1,
                  'username': 'minhanh',
                  'displayName': 'Minh Anh',
                  'emoji': reaction['emoji'],
                },
          ],
          'hasMore': false,
        };
      }
      if (method == 'DELETE') {
        m.addAll({
          'deleted': true,
          'text': '',
          'attachments': [],
          'reactions': [],
        });
      } else if (method == 'PATCH') {
        m.addAll({
          'text': data['text'],
          'editedAt': DateTime.now().toIso8601String(),
        });
      } else {
        // Like the server: one reaction per viewer, the same emoji again
        // takes it off, and other people's reactions stay.
        m['reactions'] = optimisticMessageReactions(
          objects(m['reactions']),
          data['emoji'].toString(),
        );
      }
      return m;
    }
    if (parts[1] == 'friends') {
      if (method == 'GET') {
        return friends
            .where(
              (f) =>
                  f['status'] == (parts.length == 2 ? 'accepted' : 'pending'),
            )
            .toList();
      }
      final id = int.parse(parts[2]);
      if (method == 'DELETE') {
        friends.removeWhere((f) => f['id'] == id);
        return {};
      }
      friends.removeWhere((f) => f['id'] == id);
      friends.add({
        ...people.firstWhere((p) => p['id'] == id),
        'status': parts.length > 3 ? 'accepted' : 'pending',
        'direction': 'outgoing',
      });
      return {};
    }
    if (parts[1] == 'users') {
      if (parts.length >= 4 && parts[3] == 'profile') {
        final username = Uri.decodeComponent(parts[2]);
        final person = people.firstWhere(
          (item) =>
              item['username'] == username || item['displayName'] == username,
          orElse: () => {
            'id': ++serial,
            'username': username,
            'displayName': username,
            'online': false,
          },
        );
        return {
          ...person,
          'avatarSet': false,
          'coverSet': false,
          'bio': 'Kết nối với bạn bè trên Sovo',
          'city': 'Việt Nam',
          'allowFriendRequests': true,
          'updatedAt': DateTime.now().toIso8601String(),
        };
      }
      if (parts[2] == 'nearby') {
        if (method == 'DELETE') {
          nearbyEnabled = false;
          return {};
        }
        nearbyEnabled = true;
        return {
          'users': people.map((p) => {...p, 'distanceKm': 0.8}).toList(),
          'expiresAt': DateTime.now()
              .add(const Duration(minutes: 10))
              .toUtc()
              .toIso8601String(),
          'radiusKm': data['radiusKm'] ?? 5,
        };
      }
      final query = uri.queryParameters['q'] ?? '';
      return people.where((p) => '${p['username']}'.contains(query)).toList();
    }
    if (parts[1] == 'calls' && parts.length > 2 && parts[2] == 'history') {
      return [
        {
          'id': 'demo-call-1',
          'conversationId': 2,
          'createdBy': 1,
          'mediaType': 'audio',
          'status': 'ended',
          'joined': true,
          'declined': false,
          'isGroup': false,
          'createdAt': DateTime.now()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          'startedAt': DateTime.now()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          'endedAt': DateTime.now()
              .subtract(const Duration(minutes: 119))
              .toIso8601String(),
        },
      ];
    }
    if (parts[1] == 'feed' && parts.length >= 3 && parts[2] == 'mentions') {
      if (parts.length == 3 && method == 'GET') return postMentions;
      if (parts.length == 4 && parts[3] == 'read-all' && method == 'POST') {
        for (final mention in postMentions) {
          mention['readAt'] ??= DateTime.now().toUtc().toIso8601String();
        }
        return null;
      }
      if (parts.length == 5 &&
          ['read', 'unread', 'hide'].contains(parts[4]) &&
          method == 'POST') {
        final mention = postMentions.firstWhere(
          (item) => '${item['id']}' == parts[3],
        );
        if (parts[4] == 'hide') {
          postMentions.remove(mention);
        } else {
          mention['readAt'] = parts[4] == 'read'
              ? DateTime.now().toUtc().toIso8601String()
              : null;
        }
        return {...mention};
      }
    }
    if (parts[1] == 'posts') {
      if (parts.length == 3 && parts[2] == 'nearby' && method == 'POST') {
        return {'posts': [], 'nextCursor': null};
      }
      if (parts.length == 2) {
        if (method == 'POST') {
          final p = {
            'id': ++serial,
            'author': user['displayName'],
            ...data,
            'likes': 0,
            'liked': false,
            'comments': [],
            'createdAt': DateTime.now().toIso8601String(),
          };
          posts.insert(0, p);
          return p;
        }
        final author = uri.queryParameters['author'];
        if (author != null) {
          final peopleMatches = people.where(
            (person) =>
                person['username'] == author || person['displayName'] == author,
          );
          final alias = peopleMatches.isNotEmpty
              ? peopleMatches.first['displayName']?.toString()
              : null;
          return posts
              .where(
                (p) =>
                    p['author'] == author ||
                    p['authorDisplayName'] == author ||
                    (alias != null && p['author'] == alias),
              )
              .toList();
        }
        if (uri.queryParameters['scope'] == 'saved') {
          return posts.where((p) => p['saved'] == true).toList();
        }
        if (uri.queryParameters['scope'] == 'following') {
          final authors = <Object?>{user['username'], user['displayName']};
          for (final friend in friends.where(
            (f) => f['status'] == 'accepted',
          )) {
            authors.add(friend['username']);
            authors.add(friend['displayName']);
          }
          authors.remove(null);
          final before = int.tryParse(uri.queryParameters['before'] ?? '');
          final limit = int.tryParse(uri.queryParameters['limit'] ?? '') ?? 15;
          final query = uri.queryParameters['q']?.toLowerCase() ?? '';
          return posts
              .where(
                (p) =>
                    authors.contains(p['author']) &&
                    (before == null || (p['id'] as int) < before) &&
                    (query.isEmpty ||
                        '${p['content']} ${p['author']}'.toLowerCase().contains(
                          query,
                        )),
              )
              .take(limit.clamp(1, 100))
              .toList();
        }
        if (uri.queryParameters['scope'] == 'mine') {
          return posts
              .where(
                (p) =>
                    p['author'] == user['username'] ||
                    p['author'] == user['displayName'],
              )
              .toList();
        }
        return posts;
      }
      final p = posts.firstWhere((p) => '${p['id']}' == parts[2]);
      if (parts.length == 4 && parts[3] == 'thread-parts' && method == 'POST') {
        final thread = [...objects(p['threadParts'])];
        thread.add({
          'id': ++serial,
          'position': data['position'],
          'content': data['content'],
          'createdAt': DateTime.now().toIso8601String(),
        });
        p['threadParts'] = thread;
        return {...p};
      }
      if (parts.length == 3) {
        if (method == 'GET') return {...p};
        if (method == 'DELETE') {
          if (p['repostKind'] == 'quick' && p['originalPost'] is Map) {
            final originalId = (p['originalPost'] as Map)['id'];
            for (final source in posts.where(
              (item) => item['id'] == originalId,
            )) {
              source['myRepostId'] = 0;
              source['repostCount'] =
                  (((source['repostCount'] as num?)?.toInt() ?? 1) - 1).clamp(
                    0,
                    999999,
                  );
            }
          }
          posts.removeWhere((item) => item['id'] == p['id']);
          return {};
        }
        if (method == 'PATCH') {
          p.addAll(data);
          return {...p};
        }
      }
      if (parts.length >= 4 && parts[3] == 'reactions' && method == 'GET') {
        return {
          'items': [
            if ((p['likes'] as num?)?.toInt() != 0)
              {
                'userId': 2,
                'username': 'linhnguyen',
                'displayName': 'Linh Nguyễn',
                'emoji': '👍',
              },
          ],
          'hasMore': false,
        };
      }
      if (parts.length >= 4 &&
          method == 'POST' &&
          (parts[3] == 'like' || parts[3] == 'reactions')) {
        final emoji = parts[3] == 'like'
            ? '👍'
            : data['emoji']?.toString() ?? '👍';
        final old =
            p['myReaction']?.toString() ?? (p['liked'] == true ? '👍' : '');
        final next = old == emoji ? '' : emoji;
        p['liked'] = next.isNotEmpty;
        p['myReaction'] = next;
        p['likes'] =
            ((p['likes'] as num?)?.toInt() ?? 0) +
            (next.isNotEmpty ? 1 : 0) -
            (old.isNotEmpty ? 1 : 0);
        return {...p};
      }
      if (parts.length >= 4 && parts[3] == 'save') {
        p['saved'] = p['saved'] != true;
        return {...p};
      }
      if (parts.length == 4 && parts[3] == 'repost') {
        final existing = (p['myRepostId'] as num?)?.toInt() ?? 0;
        if (method == 'DELETE') {
          if (existing > 0) {
            posts.removeWhere((item) => item['id'] == existing);
            p['repostCount'] = ((p['repostCount'] as num?)?.toInt() ?? 1) - 1;
            p['myRepostId'] = 0;
          }
          return {};
        }
        final kind = data['kind']?.toString() ?? '';
        if (kind == 'quick' && existing > 0) return {...p};
        if (kind != 'quick' && kind != 'quote') {
          throw const ApiError('Loại đăng lại không hợp lệ.', 400);
        }
        final original = <String, dynamic>{
          'id': p['id'],
          'author': p['author'],
          'authorDisplayName': p['authorDisplayName'],
          'content': p['content'],
          'attachments': p['attachments'] ?? [],
        };
        final repost = <String, dynamic>{
          'id': ++serial,
          'author': user['username'],
          'authorDisplayName': user['displayName'],
          'content': kind == 'quote' ? (data['content'] ?? '') : '',
          'repostKind': kind,
          'originalPost': original,
          'visibility': 'public',
          'likes': 0,
          'liked': false,
          'comments': <Json>[],
          'createdAt': DateTime.now().toIso8601String(),
        };
        posts.insert(0, repost);
        p['repostCount'] = ((p['repostCount'] as num?)?.toInt() ?? 0) + 1;
        if (kind == 'quick') p['myRepostId'] = repost['id'];
        return {...p};
      }
      if (parts.length >= 5 && parts[3] == 'comments') {
        final comments = (p['comments'] as List).cast<Json>();
        final comment = comments.firstWhere(
          (item) => '${item['id']}' == parts[4],
        );
        if (parts.length == 6 && parts[5] == 'like') {
          comment['liked'] = method == 'PUT';
          return {...p};
        }
        if (method == 'DELETE') {
          comments.removeWhere((item) => item['id'] == comment['id']);
          return {...p};
        }
        if (method == 'PATCH') {
          comment['content'] = data['content'];
          return {...p};
        }
      }
      final comment = {
        'id': ++serial,
        'author': user['displayName'],
        ...data,
        'createdAt': DateTime.now().toIso8601String(),
      };
      (p['comments'] as List).add(comment);
      return p;
    }
    if (uri.path == '/api/stories/highlights' && method == 'GET') {
      return stories
          .where(
            (story) =>
                story['author'] == uri.queryParameters['username'] &&
                story['title'] != null,
          )
          .toList();
    }
    if (parts[1] == 'stories') {
      if (parts.length == 4) {
        final story = stories.firstWhere(
          (item) => '${item['id']}' == parts[2],
          orElse: () => <String, dynamic>{},
        );
        if (story.isEmpty) throw const ApiError('Story không tồn tại.', 404);
        if (parts[3] == 'view' && method == 'PUT') return {};
        if (parts[3] == 'like') {
          if (method == 'PUT') story['myReaction'] = data['emoji'];
          if (method == 'DELETE') story.remove('myReaction');
          return {
            'liked': story['myReaction'] != null,
            'emoji': story['myReaction'],
          };
        }
        if (parts[3] == 'views' && method == 'GET') {
          return {'total': 0, 'viewers': <Json>[]};
        }
        if (parts[3] == 'highlight') {
          if (method == 'PUT') story['title'] = data['title'];
          if (method == 'DELETE') story.remove('title');
          return {};
        }
      }
      if (method == 'DELETE') {
        stories.removeWhere((s) => '${s['id']}' == parts.last);
        return {};
      }
      if (method == 'POST') {
        final s = {
          'id': ++serial,
          'author': user['username'],
          ...data,
          'createdAt': DateTime.now().toIso8601String(),
          'expiresAt': DateTime.now()
              .add(const Duration(hours: 24))
              .toIso8601String(),
        };
        stories.insert(0, s);
        return s;
      }
      return stories.where((s) {
        final exp = DateTime.tryParse(s['expiresAt']?.toString() ?? '');
        return exp == null || exp.isAfter(DateTime.now());
      }).toList();
    }
    throw const ApiError('Thao tác này cần đăng nhập tài khoản thật.');
  }
}
