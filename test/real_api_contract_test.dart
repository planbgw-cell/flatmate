import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_refresher.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/network/api_client.dart';
import 'package:flatmate_app/core/network/api_exception.dart';
import 'package:flatmate_app/core/network/media_url.dart';
import 'package:flatmate_app/features/post_create/data/image_upload_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flatmate_app/features/auth/data/repositories/dio_auth_repository.dart';
import 'package:flatmate_app/features/block_report/data/dio_block_report_repository.dart';
import 'package:flatmate_app/features/block_report/domain/models/report_reason.dart';
import 'package:flatmate_app/features/chat/data/repositories/dio_chat_repository.dart';
import 'package:flatmate_app/features/feed/data/repositories/dio_feed_repository.dart';
import 'package:flatmate_app/features/feed/domain/models/feed_item.dart';
import 'package:flatmate_app/features/feed/domain/repositories/feed_repository.dart';
import 'package:flatmate_app/features/location/data/repositories/dio_location_repository.dart';
import 'package:flatmate_app/features/location/domain/models/location_item.dart';
import 'package:flatmate_app/features/notice/data/dio_notice_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Contract tests against the FastAPI OpenAPI schema (`/api/v1`).
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  final (int, Object?) Function(RequestOptions options) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = respond(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _config = AppConfig(
  environment: AppEnvironment.production,
  apiBaseUrl: 'http://api.test/api/v1',
  appName: 'Flatmate',
  useMockApi: false,
);

const _jeongja = LocationItem(
  id: '12',
  cityName: '성남시',
  districtName: '분당구',
  dongName: '정자동',
  latitude: 37.3656,
  longitude: 127.1083,
);

Map<String, dynamic> _feedOut({
  required int id,
  required String title,
  required String publishedAt,
  int authorId = 1,
  String feedType = 'REAL_ESTATE',
}) {
  return {
    'id': id,
    'feed_type': feedType,
    'status': 'PUBLISHED',
    'title': title,
    'content': '본문 $id',
    'source': 'APP',
    'author_id': authorId,
    'address': '성남시 분당구 정자동',
    'lat': 37.3656,
    'lng': 127.1083,
    'distance_m': 0.0,
    'extra': {
      'neighborhood': '정자동',
      'price_or_condition': '보증금 500 / 월세 60',
      'thumbnail_url': 'https://picsum.photos/seed/$id/400/400',
      'author_nickname': '판매자',
      'badges': ['housing'],
      'detail_meta': {'보증금/월세': '500 / 60'},
    },
    'published_at': publishedAt,
    'created_at': publishedAt,
  };
}

/// Refresher of the most recent [_client] (shares the fake adapter).
late TokenRefresher _refresher;

Future<(ApiClient, _FakeAdapter, TokenStorage)> _client(
  (int, Object?) Function(RequestOptions options) respond, {
  bool signedIn = true,
  Duration accessExpiresIn = const Duration(hours: 1),
}) async {
  final tokens = TokenStorage();
  if (signedIn) {
    await tokens.save(
      accessToken: 'jwt-abc',
      refreshToken: 'refresh-xyz',
      userId: '7',
      expiresIn: accessExpiresIn,
      refreshExpiresIn: const Duration(days: 14),
    );
  }
  final adapter = _FakeAdapter(respond);
  _refresher = TokenRefresher(tokens: tokens, baseUrl: _config.apiBaseUrl)
    ..dio.httpClientAdapter = adapter;
  final api = ApiClient(tokens: tokens, refresher: _refresher, config: _config);
  api.dio.httpClientAdapter = adapter;
  return (api, adapter, tokens);
}

Map<String, dynamic> _tokenResponse(String access) => {
      'access_token': access,
      'refresh_token': 'refresh-xyz',
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_expires_in': 1209600,
      'user': {
        'id': 7,
        'email': 'qa@example.com',
        'nickname': 'QA',
        'is_active': true,
        'created_at': '2026-10-18T03:00:00Z',
      },
    };

final _me = <String, dynamic>{
  'id': 7,
  'email': 'qa@example.com',
  'nickname': 'QA',
  'is_active': true,
  'created_at': '2026-10-18T03:00:00Z',
};

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('dev config targets the real FastAPI server', () {
    expect(AppConfig.development.apiBaseUrl, contains('121.133.47.161:8000'));
    expect(AppConfig.development.apiBaseUrl, endsWith('/api/v1'));
  });

  group('feeds', () {
    test('GET /feeds sends feed_type · lat/lng · radius_m and maps FeedOut',
        () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            'total': 2,
            'page': 1,
            'limit': 10,
            'items': [
              _feedOut(
                id: 1,
                title: '오래된 글',
                publishedAt: '2026-10-18T03:00:00Z',
              ),
              _feedOut(
                id: 3,
                title: '새 글',
                publishedAt: '2026-10-18T04:00:00Z',
              ),
            ],
          },
        ),
      );
      final items = await DioFeedRepository(api).fetchFeeds(
        page: 1,
        category: FeedCategory.housing.name,
        location: _jeongja,
        radiusKm: 3,
      );

      final query = adapter.requests.single.queryParameters;
      expect(adapter.requests.single.path, '/feeds');
      expect(query['feed_type'], 'REAL_ESTATE');
      expect(query['lat'], 37.3656);
      expect(query['lng'], 127.1083);
      expect(query['radius_m'], 3000);
      expect(query['limit'], 10);

      expect(query['sort'], 'latest');
      // Server owns ordering now (`sort=`), so the client keeps it as-is.
      expect(items.map((e) => e.title), ['오래된 글', '새 글']);
      final item = items.first;
      expect(item.id, '1');
      expect(item.category, FeedCategory.housing);
      expect(item.authorId, '1');
      expect(item.authorName, '판매자');
      expect(item.neighborhood, '정자동');
      expect(item.priceOrCondition, '보증금 500 / 월세 60');
      expect(item.description, '본문 1');
      expect(item.badges, [FeedBadge.housing]);
    });

    test('category all omits feed_type', () async {
      final (api, adapter, _) = await _client(
        (_) => (200, {'total': 0, 'page': 1, 'limit': 10, 'items': []}),
      );
      await DioFeedRepository(api).fetchFeeds(page: 1, location: _jeongja);
      expect(
        adapter.requests.single.queryParameters.containsKey('feed_type'),
        isFalse,
      );
    });

    test('POST /feeds carries Bearer JWT, image_urls and typed extra_meta',
        () async {
      const meta = {
        'room_type': 'ONE_ROOM',
        'deposit': 500,
        'monthly_rent': 50,
        'is_short_term': false,
      };
      final (api, adapter, _) = await _client(
        (o) => (
          201,
          {
            ..._feedOut(
              id: 9,
              title: '정자동 원룸',
              publishedAt: '2026-10-18T05:00:00Z',
              authorId: 7,
            ),
            'extra': null,
            'extra_meta': meta,
            'image_urls': ['/static/images/a.png', '/static/images/b.jpg'],
            'thumbnail_url': '/static/images/a.png',
          },
        ),
      );
      final created = await DioFeedRepository(api).createPost(
        FeedItem(
          id: 'f-new-1',
          title: '정자동 원룸',
          neighborhood: '정자동',
          postedAt: DateTime.now(),
          priceOrCondition: '',
          thumbnailUrl: '/static/images/a.png',
          imageUrls: const ['/static/images/a.png', '/static/images/b.jpg'],
          likeCount: 0,
          chatCount: 0,
          category: FeedCategory.housing,
          badges: const [],
          isBumped: false,
          description: '역세권 원룸',
          extraMeta: meta,
        ),
        location: _jeongja,
      );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer jwt-abc');
      final body = request.data as Map<String, dynamic>;
      expect(body['feed_type'], 'REAL_ESTATE');
      expect(body['content'], '역세권 원룸');
      expect(body['lat'], 37.3656);
      expect(body['address'], '성남시 분당구 정자동');
      expect(body['image_urls'], ['/static/images/a.png', '/static/images/b.jpg']);
      expect(body['extra_meta'], meta);
      expect(body.containsKey('extra'), isFalse);

      expect(created.id, '9');
      expect(created.imageUrls, [
        'http://121.133.47.161:8000/static/images/a.png',
        'http://121.133.47.161:8000/static/images/b.jpg',
      ]);
      expect(created.thumbnailUrl,
          'http://121.133.47.161:8000/static/images/a.png');
      expect(created.priceOrCondition, '보증금 500 / 월세 50');
      expect(created.detailMeta['방 종류'], '원룸');
      expect(created.detailMeta['보증금'], '500만원');
      expect(created.badges, [FeedBadge.housing]);
      expect(created.neighborhood, '정자동');
    });

    test('FeedOut author_nickname / profile image / price_text win', () async {
      final (api, _, _) = await _client(
        (_) => (
          200,
          {
            'total': 2,
            'page': 1,
            'limit': 10,
            'items': [
              {
                ..._feedOut(id: 7, title: '선풍기', publishedAt: '2026-10-22T00:00:00Z'),
                'feed_type': 'GENERAL',
                'extra': null,
                'extra_meta': {'price': 15000, 'is_free': false, 'can_negotiate': true},
                'author_nickname': '정자동주민',
                'author_profile_image': '/static/images/me.png',
                'price_text': '15,000원',
              },
              {
                ..._feedOut(id: 8, title: '수집 공고', publishedAt: '2026-10-22T00:00:00Z'),
                'feed_type': 'JOB',
                'extra': null,
                'extra_meta': {'pay_type': 'HOURLY', 'pay_amount': 10030},
                'author_nickname': null,
                'price_text': '시급 10,030원',
              },
            ],
          },
        ),
      );
      final items = await DioFeedRepository(api).fetchFeeds(page: 1);

      expect(items[0].authorName, '정자동주민');
      expect(items[0].authorAvatarUrl,
          'http://121.133.47.161:8000/static/images/me.png');
      expect(items[0].priceOrCondition, '15,000원');
      expect(items[0].detailMeta['가격'], '15,000원');
      expect(items[1].authorName, '이웃');
      expect(items[1].authorAvatarUrl, isNull);
      expect(items[1].priceOrCondition, '시급 10,030원');
    });

    test('typed JOB / GENERAL extra_meta derive price labels', () async {
      final (api, _, _) = await _client(
        (_) => (
          200,
          {
            'total': 2,
            'page': 1,
            'limit': 10,
            'items': [
              {
                ..._feedOut(id: 4, title: '알바', publishedAt: '2026-10-18T05:00:00Z'),
                'feed_type': 'JOB',
                'extra': null,
                'extra_meta': {
                  'pay_type': 'HOURLY',
                  'pay_amount': 11000,
                  'work_days': '토,일',
                  'work_hours': '09:00~13:00',
                },
              },
              {
                ..._feedOut(id: 5, title: '나눔', publishedAt: '2026-10-18T05:00:00Z'),
                'feed_type': 'GENERAL',
                'extra': null,
                'extra_meta': {'is_free': true, 'can_negotiate': false},
              },
            ],
          },
        ),
      );
      final items = await DioFeedRepository(api).fetchFeeds(page: 1);
      expect(items[0].priceOrCondition, '시급 11,000원');
      expect(items[0].detailMeta['근무 요일'], '토·일');
      expect(items[1].priceOrCondition, '나눔');
      expect(items[1].badges, [FeedBadge.market, FeedBadge.sharing]);
    });

    test('non-numeric ids resolve to null without a request', () async {
      final (api, adapter, _) = await _client((_) => (404, null));
      expect(await DioFeedRepository(api).fetchById('f-101'), isNull);
      expect(adapter.requests, isEmpty);
    });
  });

  group('auth', () {
    test('login maps TokenResponse; 401 becomes a Korean message', () async {
      final (api, adapter, _) = await _client(
        (o) => o.data['password'] == 'Flatmate123!'
            ? (
                200,
                {
                  'access_token': 'eyJ.test',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'user': {
                    'id': 3,
                    'email': 'qa@example.com',
                    'nickname': 'QA',
                    'is_active': true,
                    'created_at': '2026-10-18T03:00:00Z',
                  },
                },
              )
            : (401, {'detail': 'Incorrect email or password'}),
        signedIn: false,
      );
      final repo = DioAuthRepository(api);
      final session =
          await repo.login(email: 'qa@example.com', password: 'Flatmate123!');
      expect(session.accessToken, 'eyJ.test');
      expect(session.expiresIn, const Duration(hours: 1));
      expect(session.user.id, '3');
      expect(adapter.requests.first.headers.containsKey('Authorization'),
          isFalse);

      await expectLater(
        repo.login(email: 'qa@example.com', password: 'wrong'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', contains('비밀번호')),
        ),
      );
    });

    test('duplicate signup (409) is reported in Korean', () async {
      final (api, _, _) = await _client(
        (_) => (409, {'detail': 'email already registered'}),
        signedIn: false,
      );
      await expectLater(
        DioAuthRepository(api).signup(
          email: 'qa@example.com',
          password: 'Flatmate123!',
          nickname: 'QA',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', '이미 가입된 이메일입니다.'),
        ),
      );
    });

    test('signup sends location_id; UserOut maps primary_location', () async {
      final (api, adapter, _) = await _client(
        (_) => (
          201,
          {
            ..._me,
            'primary_location': {
              'id': 12,
              'name': '정자동',
              'full_name': '성남시 분당구 정자동',
              'sido': '경기도',
              'sigungu': '성남시 분당구',
              'dong': '정자동',
              'region_code': '4113554500',
              'lat': 37.3656,
              'lng': 127.1083,
            },
            'location_verified_at': '2026-10-20T10:17:26Z',
          },
        ),
        signedIn: false,
      );
      final user = await DioAuthRepository(api).signup(
        email: 'qa@example.com',
        password: 'Flatmate123!',
        nickname: 'QA',
        locationId: 12,
      );
      expect(adapter.requests.single.data['location_id'], 12);
      expect(user.primaryLocation?.id, '12');
      expect(user.primaryLocation?.fullName, '성남시 분당구 정자동');
      expect(user.locationVerifiedAt, DateTime.utc(2026, 10, 20, 10, 17, 26));
    });

    test('signup without a dong omits location_id', () async {
      final (api, adapter, _) = await _client(
        (_) => (201, _me),
        signedIn: false,
      );
      final user = await DioAuthRepository(api).signup(
        email: 'qa@example.com',
        password: 'Flatmate123!',
        nickname: 'QA',
      );
      expect(
        (adapter.requests.single.data as Map).containsKey('location_id'),
        isFalse,
      );
      expect(user.primaryLocation, isNull);
    });

    test('updateLocation → PATCH /auth/location {location_id}', () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            ..._me,
            'primary_location': {
              'id': 10,
              'name': '청룡동',
              'full_name': '관악구 청룡동',
              'dong': '청룡동',
              'lat': 37.4812,
              'lng': 126.9527,
            },
          },
        ),
      );
      final user = await DioAuthRepository(api).updateLocation(10);
      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/auth/location');
      expect(request.data, {'location_id': 10});
      expect(request.headers['Authorization'], 'Bearer jwt-abc');
      expect(user.primaryLocation?.fullName, '관악구 청룡동');
    });

    test('401 → POST /auth/refresh once → replays requests with new token',
        () async {
      final (api, adapter, tokens) = await _client((o) {
        if (o.path == '/auth/refresh') return (200, _tokenResponse('jwt-new'));
        final auth = o.headers['Authorization'];
        return auth == 'Bearer jwt-new'
            ? (200, _me)
            : (401, {'detail': 'Could not validate credentials'});
      });
      final repo = DioAuthRepository(api);

      final results = await Future.wait([repo.getMe(), repo.getMe()]);

      expect(results.map((u) => u.id), ['7', '7']);
      final refreshCalls =
          adapter.requests.where((r) => r.path == '/auth/refresh').toList();
      expect(refreshCalls, hasLength(1));
      expect(refreshCalls.single.data, {'refresh_token': 'refresh-xyz'});
      expect(refreshCalls.single.headers.containsKey('Authorization'), isFalse);
      expect(tokens.accessToken, 'jwt-new');
      expect(tokens.hasSession, isTrue);
    });

    test('locally expired access token is refreshed before the request',
        () async {
      final (api, adapter, tokens) = await _client(
        (o) => o.path == '/auth/refresh'
            ? (200, _tokenResponse('jwt-new'))
            : (200, _me),
        accessExpiresIn: Duration.zero,
      );
      await DioAuthRepository(api).getMe();
      expect(adapter.requests.map((r) => r.path), ['/auth/refresh', '/auth/me']);
      expect(adapter.requests.last.headers['Authorization'], 'Bearer jwt-new');
      expect(tokens.isAccessTokenFresh, isTrue);
    });

    test('rejected refresh token clears the session and flags expiry',
        () async {
      final (api, _, tokens) = await _client(
        (o) => o.path == '/auth/refresh'
            ? (401, {'detail': 'Invalid or expired refresh token'})
            : (401, {'detail': 'Could not validate credentials'}),
      );
      await expectLater(
        DioAuthRepository(api).getMe(),
        throwsA(isA<ApiException>()),
      );
      expect(tokens.hasSession, isFalse);
      expect(tokens.sessionExpired, isTrue);
    });

    test('login stores both tokens', () async {
      final (api, _, _) = await _client(
        (_) => (200, _tokenResponse('jwt-login')),
        signedIn: false,
      );
      final session = await DioAuthRepository(api)
          .login(email: 'qa@example.com', password: 'Flatmate123!');
      expect(session.refreshToken, 'refresh-xyz');
      expect(session.refreshExpiresIn, const Duration(days: 14));
    });
  });

  group('chat', () {
    test('createOrGetRoom posts peer_id/feed_id; messages map isMine',
        () async {
      final (api, adapter, tokens) = await _client((o) {
        if (o.method == 'POST' && o.path == '/chats/rooms') {
          return (
            200,
            {
              'id': 5,
              'feed_id': 1,
              'user_a_id': 1,
              'user_b_id': 7,
              'peer_id': 1,
              'peer_nickname': '판매자닉',
              'peer_profile_image': null,
              'last_message': '네 가능합니다',
              'last_message_at': '2026-10-18T03:02:00Z',
              'unread_count': 2,
              'created_at': '2026-10-18T03:00:00Z',
            },
          );
        }
        return (
          200,
          [
            {
              'id': 11,
              'room_id': 5,
              'sender_id': 7,
              'content': '안녕하세요',
              'created_at': '2026-10-18T03:01:00Z',
              'read_at': '2026-10-18T03:01:30Z',
              'is_read': true,
            },
            {
              'id': 12,
              'room_id': 5,
              'sender_id': 1,
              'content': '네 가능합니다',
              'created_at': '2026-10-18T03:02:00Z',
              'read_at': null,
              'is_read': false,
            },
          ],
        );
      });
      final repo = DioChatRepository(api, tokens, _refresher);
      final feed = FeedItem(
        id: '1',
        title: '정자동 원룸',
        neighborhood: '정자동',
        postedAt: DateTime.now(),
        priceOrCondition: '보증금 500 / 월세 60',
        thumbnailUrl: '',
        likeCount: 0,
        chatCount: 0,
        category: FeedCategory.housing,
        badges: const [],
        isBumped: false,
        authorName: '판매자',
        authorId: '1',
      );

      final room = await repo.createOrGetRoom(feed);
      final create = adapter.requests.single;
      expect(create.data, {'peer_id': 1, 'feed_id': 1});
      expect(create.headers['Authorization'], 'Bearer jwt-abc');
      expect(room.id, '5');
      expect(room.opponentName, '판매자닉');
      expect(room.unreadCount, 2);
      expect(room.feedTitle, '정자동 원룸');
      expect(room.lastMessage, '네 가능합니다');

      final messages = await repo.getMessages('5');
      expect(messages.map((m) => m.isMine), [true, false]);
      expect(messages.map((m) => m.isRead), [true, false]);
      expect(messages.first.message, '안녕하세요');

      await expectLater(
        repo.createOrGetRoom(feed.copyWith(authorId: '7')),
        throwsA(isA<ApiException>()),
      );
    });

    test('sendMessage posts {content}', () async {
      final (api, adapter, tokens) = await _client(
        (_) => (
          201,
          {
            'id': 13,
            'room_id': 5,
            'sender_id': 7,
            'content': '내일 볼 수 있을까요?',
            'created_at': '2026-10-18T03:03:00Z',
          },
        ),
      );
      final repo =
          DioChatRepository(api, tokens, _refresher);
      final sent = await repo.sendMessage('5', '내일 볼 수 있을까요?');
      expect(adapter.requests.single.path, '/chats/rooms/5/messages');
      expect(adapter.requests.single.data, {'content': '내일 볼 수 있을까요?'});
      expect(sent.isMine, isTrue);

      await repo.markRoomRead('5');
      expect(adapter.requests.last.path, '/chats/rooms/5/read');
      expect(adapter.requests.last.method, 'POST');
    });

    test('room list binds peer/unread/last message with no per-room calls',
        () async {
      final (api, adapter, tokens) = await _client((o) {
        if (o.path == '/chats/rooms') {
          return (
            200,
            [
              for (final id in [1, 2])
                {
                  'id': id,
                  'feed_id': 100 + id,
                  'user_a_id': 7,
                  'user_b_id': 10 + id,
                  'peer_id': 10 + id,
                  'peer_nickname': '이웃$id',
                  'last_message': '메시지$id',
                  'last_message_at': '2026-10-18T0$id:00:00Z',
                  'unread_count': id,
                  'feed_title': '매물$id',
                  'feed_thumbnail': '/static/images/room$id.png',
                  'feed_price_text': '${id}5,000원',
                  'created_at': '2026-10-18T00:00:00Z',
                },
            ],
          );
        }
        return (404, null);
      });
      final rooms =
          await DioChatRepository(api, tokens, _refresher).getChatRooms();
      // Single request: no per-room /feeds/{id} lookups.
      expect(adapter.requests.map((r) => r.path), ['/chats/rooms']);
      expect(rooms.map((r) => r.opponentName), ['이웃2', '이웃1']);
      expect(rooms.map((r) => r.opponentUserId), ['12', '11']);
      expect(rooms.map((r) => r.unreadCount), [2, 1]);
      expect(rooms.first.lastMessage, '메시지2');
      expect(rooms.first.feedTitle, '매물2');
      expect(rooms.first.feedPrice, '25,000원');
      expect(
        rooms.first.feedThumbnail,
        'http://121.133.47.161:8000/static/images/room2.png',
      );
    });
  });

  group('likes · trade status · my lists', () {
    test('POST/DELETE /feeds/{id}/like map LikeOut', () async {
      final (api, adapter, _) = await _client(
        (o) => (
          200,
          {
            'feed_id': 7,
            'is_liked': o.method == 'POST',
            'like_count': o.method == 'POST' ? 3 : 2,
          },
        ),
      );
      final repo = DioFeedRepository(api);

      final liked = await repo.toggleLike('7', currentlyLiked: false);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/feeds/7/like');
      expect(adapter.requests.last.headers['Authorization'], 'Bearer jwt-abc');
      expect(liked, (isLiked: true, likeCount: 3));

      final unliked = await repo.toggleLike('7', currentlyLiked: true);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/feeds/7/like');
      expect(unliked, (isLiked: false, likeCount: 2));
    });

    test('PATCH status · DELETE feed · FeedOut trade/like fields', () async {
      final (api, adapter, _) = await _client((o) {
        if (o.method == 'DELETE') return (204, null);
        return (
          200,
          {
            ..._feedOut(id: 7, title: '선풍기', publishedAt: '2026-10-22T00:00:00Z'),
            'trade_status': 'RESERVED',
            'like_count': 4,
            'is_liked': true,
          },
        );
      });
      final repo = DioFeedRepository(api);

      final updated = await repo.updateTradeStatus('7', TradeStatus.reserved);
      expect(adapter.requests.last.method, 'PATCH');
      expect(adapter.requests.last.path, '/feeds/7/status');
      expect(adapter.requests.last.data, {'trade_status': 'RESERVED'});
      expect(updated.tradeStatus, TradeStatus.reserved);
      expect(updated.likeCount, 4);
      expect(updated.isFavorite, isTrue);

      await repo.deleteFeed('7');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/feeds/7');
    });

    test('PATCH /feeds/{id} sends FeedUpdate and maps the edited FeedOut',
        () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            ..._feedOut(id: 7, title: '선풍기 (수정)', publishedAt: '2026-10-22T00:00:00Z'),
            'content': '리모컨 포함',
            'extra_meta': {'price': 12000, 'is_free': false, 'can_negotiate': true},
            'price_text': '12,000원',
            'image_urls': ['/static/images/b.png'],
            'thumbnail_url': '/static/images/b.png',
          },
        ),
      );
      final repo = DioFeedRepository(api);

      final updated = await repo.updateFeed(
        '7',
        title: '선풍기 (수정)',
        content: '리모컨 포함',
        extraMeta: const {'price': 12000, 'is_free': false, 'can_negotiate': true},
        imageUrls: const ['/static/images/b.png'],
      );
      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/feeds/7');
      expect(request.headers['Authorization'], 'Bearer jwt-abc');
      expect(request.data, {
        'title': '선풍기 (수정)',
        'content': '리모컨 포함',
        'extra_meta': {'price': 12000, 'is_free': false, 'can_negotiate': true},
        'image_urls': ['/static/images/b.png'],
      });
      expect(updated.title, '선풍기 (수정)');
      expect(updated.description, '리모컨 포함');
      expect(updated.priceOrCondition, '12,000원');
      expect(updated.imageUrls, hasLength(1));
      expect(updated.imageUrls.single, endsWith('/static/images/b.png'));
    });

    test('GET /users/me/feeds (trade_status filter) and /users/me/likes',
        () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            'total': 1,
            'page': 1,
            'limit': 50,
            'items': [
              {
                ..._feedOut(id: 9, title: '내 글', publishedAt: '2026-10-22T00:00:00Z'),
                'trade_status': 'COMPLETED',
              },
            ],
          },
        ),
      );
      final repo = DioFeedRepository(api);

      final mine = await repo.getMyFeeds(status: TradeStatus.completed);
      expect(adapter.requests.last.path, '/users/me/feeds');
      expect(adapter.requests.last.queryParameters['trade_status'], 'COMPLETED');
      expect(mine.single.tradeStatus, TradeStatus.completed);

      await repo.getMyFeeds();
      expect(
        adapter.requests.last.queryParameters.containsKey('trade_status'),
        isFalse,
      );

      await repo.getMyLikes();
      expect(adapter.requests.last.path, '/users/me/likes');
    });

    test('missing trade_status defaults to SELLING', () {
      expect(TradeStatus.fromCode(null), TradeStatus.selling);
      expect(TradeStatus.fromCode('COMPLETED'), TradeStatus.completed);
    });
  });

  group('uploads', () {
    test('POST /uploads/images sends multipart files in order', () async {
      final dir = await Directory.systemTemp.createTemp('flatmate_upload');
      // Unread multipart streams keep the files open on Windows.
      addTearDown(() => dir.delete(recursive: true).catchError((_) => dir));
      final png = File('${dir.path}/a.png')..writeAsBytesSync([1, 2, 3]);
      final heic = File('${dir.path}/b')..writeAsBytesSync([4, 5]);

      final (api, adapter, _) = await _client(
        (_) => (200, ['/static/images/x.png', '/static/images/y.jpg']),
      );
      final urls = await DioImageUploadService(api)
          .upload([XFile(png.path), XFile(heic.path)]);

      final request = adapter.requests.single;
      expect(request.path, '/uploads/images');
      expect(request.headers['Authorization'], 'Bearer jwt-abc');
      final form = request.data as FormData;
      expect(form.files.map((f) => f.key), ['files', 'files']);
      expect(form.files.map((f) => f.value.filename), ['a.png', 'b.jpg']);
      expect(
        form.files.map((f) => f.value.contentType?.mimeType),
        ['image/png', 'image/jpeg'],
      );
      expect(urls, ['/static/images/x.png', '/static/images/y.jpg']);
    });

    test('no photos → no request', () async {
      final (api, adapter, _) = await _client((_) => (200, const []));
      expect(await DioImageUploadService(api).upload(const []), isEmpty);
      expect(adapter.requests, isEmpty);
    });
  });

  test('resolveMediaUrl keeps absolute URLs and prefixes relative ones', () {
    expect(
      resolveMediaUrl('/static/images/a.png', apiBaseUrl: 'http://h:8000/api/v1'),
      'http://h:8000/static/images/a.png',
    );
    expect(resolveMediaUrl('https://cdn/x.png'), 'https://cdn/x.png');
    expect(resolveMediaUrl(null), '');
  });

  group('reports / blocks', () {
    test('POST /reports/feeds sends int feed_id · reason · details', () async {
      final (api, adapter, _) = await _client(
        (_) => (
          201,
          {
            'id': 1,
            'feed_id': 7,
            'reason': 'FRAUD',
            'details': '선입금 요구',
            'created_at': '2026-10-23T01:00:00Z',
          },
        ),
      );
      final repo = DioBlockReportRepository(api);

      await repo.reportFeed('7', ReportReason.fraud, details: ' 선입금 요구 ');
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/reports/feeds');
      expect(request.headers['Authorization'], 'Bearer jwt-abc');
      expect(request.data, {
        'feed_id': 7,
        'reason': 'FRAUD',
        'details': '선입금 요구',
      });

      await repo.reportFeed('7', ReportReason.spam, details: '  ');
      expect(adapter.requests.last.data, {'feed_id': 7, 'reason': 'SPAM'});

      await repo.reportFeed('7', ReportReason.abuse);
      expect(
        adapter.requests.last.data,
        {'feed_id': 7, 'reason': 'INAPPROPRIATE'},
      );
    });

    test('duplicate report surfaces the 400 status', () async {
      final (api, _, _) = await _client(
        (_) => (400, {'detail': 'Already reported'}),
      );
      await expectLater(
        DioBlockReportRepository(api).reportFeed('7', ReportReason.other),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });

    test('non-numeric ids are rejected without a request', () async {
      final (api, adapter, _) = await _client((_) => (200, null));
      final repo = DioBlockReportRepository(api);
      await expectLater(
        repo.reportFeed('f-1', ReportReason.spam),
        throwsA(isA<ApiException>()),
      );
      await expectLater(repo.blockUser('mock'), throwsA(isA<ApiException>()));
      expect(adapter.requests, isEmpty);
    });

    test('block POST · unblock DELETE · list maps BlockedUserOut', () async {
      final blocked = {
        'user_id': 12,
        'nickname': '판매자',
        'profile_image': '/static/images/p.png',
        'blocked_at': '2026-10-23T01:00:00Z',
      };
      final (api, adapter, _) = await _client((o) {
        if (o.method == 'DELETE') return (200, {'user_id': 12, 'is_blocked': false});
        if (o.method == 'GET') {
          return (
            200,
            [
              blocked,
              {
                'user_id': 13,
                'nickname': '이웃',
                'profile_image': null,
                'blocked_at': '2026-10-22T01:00:00Z',
              },
            ],
          );
        }
        return (200, blocked);
      });
      final repo = DioBlockReportRepository(api);

      final user = await repo.blockUser('12');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/blocks/users');
      expect(adapter.requests.last.data, {'blocked_user_id': 12});
      expect(user.userId, '12');
      expect(user.nickname, '판매자');
      expect(user.profileImageUrl, startsWith('http'));
      expect(user.profileImageUrl, endsWith('/static/images/p.png'));

      final list = await repo.getBlockedUsers();
      expect(adapter.requests.last.path, '/blocks/users');
      expect(list.map((u) => u.userId), ['12', '13']);
      expect(list.last.profileImageUrl, isNull);
      expect(list.first.blockedAt.toUtc(), DateTime.utc(2026, 10, 23, 1));

      await repo.unblockUser('12');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/blocks/users/12');
    });
  });

  test('toServerMediaPath strips the API origin only', () {
    const base = 'http://h:8000/api/v1';
    expect(
      toServerMediaPath('http://h:8000/static/images/a.png', apiBaseUrl: base),
      '/static/images/a.png',
    );
    expect(
      toServerMediaPath('/static/images/a.png', apiBaseUrl: base),
      '/static/images/a.png',
    );
    expect(
      toServerMediaPath('https://cdn/x.png', apiBaseUrl: base),
      'https://cdn/x.png',
    );
    expect(
      toServerMediaPath('http://other:8000/static/a.png', apiBaseUrl: base),
      'http://other:8000/static/a.png',
    );
  });

  test('GET /notices works signed out and maps NoticeOut', () async {
    final (api, adapter, _) = await _client(
      (_) => (
        200,
        [
          {
            'id': 3,
            'title': '서버 점검 안내',
            'content': '10/25 02:00~04:00 점검합니다.',
            'is_pinned': true,
            'created_at': '2026-10-24T01:30:00Z',
            'updated_at': '2026-10-24T02:00:00Z',
          },
          {
            'id': 2,
            'title': '검색 기능 추가',
            'content': '돋보기를 눌러 보세요.',
            'is_pinned': false,
            'created_at': '2026-10-23T05:00:00Z',
            'updated_at': '2026-10-23T05:00:00Z',
          },
        ],
      ),
      signedIn: false,
    );
    final notices = await DioNoticeRepository(api).getNotices();

    final request = adapter.requests.single;
    expect(request.method, 'GET');
    expect(request.path, '/notices');
    expect(request.queryParameters, {'limit': 50});
    expect(request.headers.containsKey('Authorization'), isFalse);
    expect(notices.map((n) => n.id), [3, 2]);
    final pinned = notices.first;
    expect(pinned.title, '서버 점검 안내');
    expect(pinned.content, '10/25 02:00~04:00 점검합니다.');
    expect(pinned.isPinned, isTrue);
    expect(pinned.createdAt.toUtc(), DateTime.utc(2026, 10, 24, 1, 30));
    expect(pinned.updatedAt.toUtc(), DateTime.utc(2026, 10, 24, 2));
    expect(notices.last.isPinned, isFalse);
  });

  test('fetchScopedFeeds: 동네소식 by location_id + public_scope, no lat/lng',
      () async {
    final (api, adapter, _) = await _client(
      (_) => (200, {'total': 0, 'page': 1, 'limit': 20, 'items': const []}),
    );
    final repo = DioFeedRepository(api);
    await repo.fetchScopedFeeds(
      category: FeedCategory.community.name,
      locationId: 15,
    );
    expect(adapter.requests.last.path, '/feeds');
    expect(adapter.requests.last.queryParameters, {
      'feed_type': 'LOCAL_NEWS',
      'location_id': 15,
      'public_scope': 'sigungu',
      'sort': 'latest',
      'page': 1,
      'limit': 20,
    });

    await repo.fetchScopedFeeds(
      category: FeedCategory.community.name,
      locationId: 15,
      scope: PublicScope.zone,
      page: 2,
    );
    final query = adapter.requests.last.queryParameters;
    expect(query['public_scope'], 'zone');
    expect(query['page'], 2);
    expect(query.keys, isNot(contains('lat')));
  });

  test(
      'fetchScopedFeeds: 부동산 zone + origin lat/lng · sort, never radius_m',
      () async {
    final (api, adapter, _) = await _client(
      (_) => (200, {'total': 0, 'page': 1, 'limit': 10, 'items': const []}),
    );
    final repo = DioFeedRepository(api);
    const origin = LocationItem(
      id: '1',
      cityName: '서울특별시',
      districtName: '서대문구',
      dongName: '신촌동',
      latitude: 37.5598,
      longitude: 126.9425,
    );
    await repo.fetchScopedFeeds(
      category: FeedCategory.housing.name,
      locationId: 1,
      scope: PublicScope.zone,
      origin: origin,
      sort: FeedSort.distance,
      pageSize: 10,
    );
    expect(adapter.requests.last.queryParameters, {
      'feed_type': 'REAL_ESTATE',
      'location_id': 1,
      'public_scope': 'zone',
      'lat': 37.5598,
      'lng': 126.9425,
      'sort': 'distance',
      'page': 1,
      'limit': 10,
    });

    await repo.fetchScopedFeeds(
      category: FeedCategory.housing.name,
      locationId: 1,
      scope: PublicScope.zone,
      sort: FeedSort.distance,
    );
    final query = adapter.requests.last.queryParameters;
    expect(query['sort'], 'latest', reason: 'distance needs an origin');
    expect(query.keys, isNot(contains('radius_m')));
  });

  test('searchFeeds sends q · dong radius · latest · page/limit', () async {
    final (api, adapter, _) = await _client(
      (_) => (
        200,
        {
          'total': 1,
          'page': 2,
          'limit': 20,
          'items': [
            _feedOut(id: 31, title: '디지털피아노 팝니다', publishedAt: '2026-10-23T00:00:00Z'),
          ],
        },
      ),
    );
    final items = await DioFeedRepository(api).searchFeeds(
      query: '디지털피아노',
      page: 2,
      location: _jeongja,
      radiusKm: 5,
    );
    final request = adapter.requests.single;
    expect(request.path, '/feeds');
    expect(request.queryParameters, {
      'q': '디지털피아노',
      'page': 2,
      'limit': 20,
      'lat': 37.3656,
      'lng': 127.1083,
      'radius_m': 5000,
      'sort': 'latest',
    });
    expect(items.single.title, '디지털피아노 팝니다');

    await DioFeedRepository(api).searchFeeds(query: '책상');
    expect(adapter.requests.last.queryParameters.containsKey('lat'), isFalse);
    expect(adapter.requests.last.queryParameters['page'], 1);
    expect(
      adapter.requests.last.queryParameters.keys,
      isNot(contains('location_id')),
    );
    expect(
      adapter.requests.last.queryParameters.keys,
      isNot(contains('public_scope')),
    );
  });

  test('searchFeeds parses 아차산 festival from 신촌 and 광장동 radius queries',
      () async {
    const festivalTitle = '[축제] 광진구 아차산 새해맞이 축제';
    final festival = {
      'id': 24173,
      'feed_type': 'LOCAL_NEWS',
      'status': 'PUBLISHED',
      'title': festivalTitle,
      'content': '서울특별시 광진구 아차산 일대 새해맞이 축제',
      'source': 'TOUR_API',
      'is_public_data': true,
      'source_name': '한국관광공사',
      'author_id': null,
      'address': '서울특별시 광진구 워커힐로 127 (광장동)',
      'lat': 37.5518970832,
      'lng': 127.1012457289,
      'extra_meta': {
        'category': 'FESTIVAL',
        'event_start_date': '2027-01-01',
        'event_end_date': '2027-01-01',
      },
      'published_at': '2026-12-14T01:48:59.398255Z',
      'created_at': '2026-12-14T01:48:58.765864Z',
    };
    const sinchon = LocationItem(
      id: '1',
      cityName: '서울',
      districtName: '서대문구',
      dongName: '신촌동',
      latitude: 37.5595,
      longitude: 126.9436,
    );
    const gwangjang = LocationItem(
      id: '583',
      cityName: '서울',
      districtName: '광진구',
      dongName: '광장동',
      latitude: 37.5468565308969,
      longitude: 127.10302571270961,
    );

    for (final dong in [sinchon, gwangjang]) {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            'total': 1,
            'page': 1,
            'limit': 20,
            'items': [festival],
          },
        ),
      );
      final items = await DioFeedRepository(api).searchFeeds(
        query: '아차산',
        location: dong,
        radiusKm: 3,
      );
      final query = adapter.requests.single.queryParameters;
      expect(query['q'], '아차산');
      expect(query['lat'], dong.latitude);
      expect(query['lng'], dong.longitude);
      expect(query['radius_m'], 3000);
      expect(query.containsKey('location_id'), isFalse);
      expect(query.containsKey('public_scope'), isFalse);
      expect(items, hasLength(1));
      expect(items.single.id, '24173');
      expect(items.single.title, festivalTitle);
      expect(items.single.category, FeedCategory.community);
      expect(items.single.isFestival, isTrue);
      expect(items.single.isPublicData, isTrue);
    }
  });

  test('GET /feeds forwards sort (distance needs coordinates)', () async {
    final (api, adapter, _) = await _client(
      (_) => (200, {'total': 0, 'page': 1, 'limit': 10, 'items': []}),
    );
    final repo = DioFeedRepository(api);
    await repo.fetchFeeds(page: 1, location: _jeongja, sort: FeedSort.distance);
    await repo.fetchFeeds(page: 1, sort: FeedSort.distance);
    expect(adapter.requests[0].queryParameters['sort'], 'distance');
    expect(adapter.requests[1].queryParameters['sort'], 'latest');
  });

  group('locations', () {
    test('getReverseGeo calls /locations/reverse-geo and maps ReverseGeoOut',
        () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          {
            'location': {
              'id': 12,
              'name': '정자동',
              'full_name': '성남시 분당구 정자동',
              'sido': '경기도',
              'sigungu': '성남시 분당구',
              'dong': '정자동',
              'region_code': '4113554500',
              'lat': 37.3656,
              'lng': 127.1083,
              'distance_m': null,
            },
            'source': 'kakao',
            'cache_distance_m': null,
          },
        ),
      );
      final location =
          await DioLocationRepository(api).getReverseGeo(37.3659, 127.1081);

      final request = adapter.requests.single;
      expect(request.path, '/locations/reverse-geo');
      expect(request.queryParameters, {'lat': 37.3659, 'lng': 127.1081});
      expect(location?.id, '12');
      expect(location?.dongName, '정자동');
      expect(location?.serverFullName, '성남시 분당구 정자동');
      expect(location?.fullName, '성남시 분당구 정자동');
      expect(location?.regionCode, '4113554500');
      expect(location?.latitude, 37.3656);
    });

    test('getReverseGeo returns null without a location payload', () async {
      final (api, _, _) = await _client((_) => (200, {'source': 'db'}));
      expect(
        await DioLocationRepository(api).getReverseGeo(37.0, 127.0),
        isNull,
      );
    });

    test('search maps LocationOut; fullName falls back to sido/sigungu/dong',
        () async {
      final (api, adapter, _) = await _client(
        (_) => (
          200,
          [
            {
              'id': 10,
              'name': '청룡동',
              'sido': '서울',
              'sigungu': '관악구',
              'dong': '청룡동',
              'lat': 37.4812,
              'lng': 126.9527,
            },
          ],
        ),
      );
      final results = await DioLocationRepository(api).search('관악');
      expect(adapter.requests.single.queryParameters['q'], '관악');
      expect(results.single.dongName, '청룡동');
      expect(results.single.fullName, '서울 관악구 청룡동');
    });
  });
}
