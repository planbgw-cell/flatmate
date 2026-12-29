import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_refresher.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/app/routes/route_names.dart';
import 'package:flatmate_app/core/network/api_client.dart';
import 'package:flatmate_app/core/network/api_exception.dart';
import 'package:flatmate_app/core/utils/external_url.dart';
import 'package:flatmate_app/features/auth/domain/models/auth_user.dart';
import 'package:flatmate_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flatmate_app/features/chat/data/repositories/dio_chat_repository.dart';
import 'package:flatmate_app/features/feed/data/mappers/feed_item_mapper.dart';
import 'package:flatmate_app/features/feed/data/repositories/dio_feed_repository.dart';
import 'package:flatmate_app/features/feed/data/repositories/mock_feed_repository.dart';
import 'package:flatmate_app/features/feed/domain/models/feed_item.dart';
import 'package:flatmate_app/features/feed/domain/repositories/feed_repository.dart';
import 'package:flatmate_app/features/feed/presentation/providers/feed_provider.dart';
import 'package:flatmate_app/features/feed/presentation/screens/feed_detail_screen.dart';
import 'package:flatmate_app/features/location/domain/models/location_item.dart';
import 'package:flatmate_app/features/map_around/presentation/providers/map_around_provider.dart';
import 'package:flatmate_app/features/mypage/presentation/pages/favorites_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _landing = 'https://flatmate.kr/api/v1/promotions/2/go';

/// `GET /promotions/2` (PromotionPublicOut, 블록타운).
Map<String, dynamic> _promotionOut({Object? authorUserId}) => {
      'id': 2,
      'title': '세금은 돌려받고, 실물 경매 자산의 수익을 공유합니다',
      'summary': '1. 벤처투자 소득공제 환급액 시뮬레이터\n2. 실물 경매 자산 수익 공유',
      'badge_label': '동네소식',
      'thumbnail_url': null,
      'gallery_urls': const <String>[],
      'link_type': 'EXTERNAL',
      'target_url': 'https://example.com/',
      'detail_body': null,
      'business_name': '블록타운',
      'address': null,
      'benefit_text': null,
      'lat': null,
      'lng': null,
      'landing_url': _landing,
      'author_user_id': authorUserId,
      'has_chat_owner': authorUserId != null,
    };

/// Promotion entry inside `GET /feeds`.
Map<String, dynamic> _promotionFeedOut() => {
      'id': -2,
      'feed_type': 'GENERAL',
      'source': 'PROMOTION',
      'title': '블록타운 홍보',
      'content': null,
      'summary': '첫 줄\n둘째 줄',
      'landing_url': _landing,
      'extra_meta': {'author_user_id': 11},
    };

/// Promotion row of `GET /users/me/likes` (FeedOut, meta in `extra_meta`).
Map<String, dynamic> _promotionLikeOut() => {
      'id': -2,
      'feed_type': 'GENERAL',
      'status': 'PUBLISHED',
      'trade_status': 'SELLING',
      'title': '세금은 돌려받고, 실물 경매 자산의 수익을 공유합니다',
      'content': '1. 벤처투자\n2. 실물 자산',
      'source': 'PROMOTION',
      'is_public_data': false,
      'source_name': '블록타운',
      'author_id': 214,
      'author_nickname': '업타운',
      'extra_meta': {
        'is_promotion': true,
        'promotion_id': 2,
        'badge_label': '동네소식',
        'benefit_text': null,
        'landing_url': _landing,
        'author_user_id': 214,
        'has_chat_owner': true,
      },
      'price_text': null,
      'image_urls': ['/static/images/promo.webp'],
      'thumbnail_url': '/static/images/promo.webp',
      'like_count': 3,
      'is_liked': true,
      'published_at': '2026-12-24T07:38:46Z',
    };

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

Future<(ApiClient, _FakeAdapter, TokenStorage, TokenRefresher)> _client(
  (int, Object?) Function(RequestOptions options) respond,
) async {
  final tokens = TokenStorage();
  await tokens.save(
    accessToken: 'jwt-abc',
    refreshToken: 'refresh-xyz',
    userId: '7',
    expiresIn: const Duration(hours: 1),
    refreshExpiresIn: const Duration(days: 14),
  );
  final adapter = _FakeAdapter(respond);
  final refresher = TokenRefresher(tokens: tokens, baseUrl: _config.apiBaseUrl)
    ..dio.httpClientAdapter = adapter;
  final api = ApiClient(tokens: tokens, refresher: refresher, config: _config);
  api.dio.httpClientAdapter = adapter;
  return (api, adapter, tokens, refresher);
}

class _SignedIn extends AuthNotifier {
  @override
  Future<AuthUser?> build() async =>
      const AuthUser(id: '7', email: 'qa@example.com', nickname: 'QA');
}

/// 관심목록 repo: [promotion] is what `GET /promotions/{id}` answers (null = 404).
class _LikesRepo extends MockFeedRepository {
  _LikesRepo({required this.likes, this.promotion, this.unlikeStatus});

  List<FeedItem> likes;
  FeedItem? promotion;
  final int? unlikeStatus;
  final fetched = <String>[];
  final likeCalls = <(String, bool)>[];

  @override
  Future<List<FeedItem>> fetchFeeds({
    required int page,
    int pageSize = 10,
    String category = 'all',
    LocationItem? location,
    double radiusKm = 3,
    FeedSort sort = FeedSort.latest,
  }) async =>
      const [];

  @override
  Future<List<FeedItem>> getMyLikes({int page = 1}) async => likes;

  @override
  Future<FeedItem?> fetchById(String id) async {
    fetched.add(id);
    return promotion;
  }

  @override
  Future<LikeResult> toggleLike(String id, {required bool currentlyLiked}) async {
    likeCalls.add((id, currentlyLiked));
    likes = likes.where((e) => e.id != id).toList();
    if (unlikeStatus != null) {
      throw ApiException.fromStatusCode(unlikeStatus);
    }
    return (isLiked: false, likeCount: 0);
  }
}

class _Feeds extends MockFeedRepository {
  @override
  Future<List<FeedItem>> fetchFeeds({
    required int page,
    int pageSize = 10,
    String category = 'all',
    LocationItem? location,
    double radiusKm = 3,
    FeedSort sort = FeedSort.latest,
  }) async =>
      const [];
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('mapping', () {
    test('feed promotion: source · landing_url · extra author · summary', () {
      final item = feedItemFromJson(_promotionFeedOut());
      expect(item.isPromotion, isTrue);
      expect(item.isPublicData, isFalse);
      expect(item.promotionId, 2);
      expect(item.authorId, '11');
      expect(item.promotionLinkUrl, _landing);
      expect(item.description, '첫 줄\n둘째 줄');
    });

    test('PromotionPublicOut → negative id, /go link, multiline body', () {
      final item = feedItemFromPromotionJson(_promotionOut(authorUserId: 11));
      expect(item.id, '-2');
      expect(item.isPromotion, isTrue);
      expect(item.authorId, '11');
      expect(item.authorName, '블록타운');
      expect(item.promotionLinkUrl, _landing);
      expect(item.description.split('\n'), hasLength(2));
    });

    test('no landing_url → external target_url fallback', () {
      final item = feedItemFromPromotionJson({
        ..._promotionOut(),
        'landing_url': null,
      });
      expect(item.authorId, isNull);
      expect(item.promotionLinkUrl, 'https://example.com/');
    });

    test('likes row (FeedOut) → promotion with badge · thumbnail · liked', () {
      final item = feedItemFromJson(_promotionLikeOut());
      expect(item.isPromotion, isTrue);
      expect(item.id, '-2');
      expect(item.extraMeta['badge_label'], '동네소식');
      expect(item.thumbnailUrl, endsWith('/static/images/promo.webp'));
      expect(item.isFavorite, isTrue);
      expect(item.likeCount, 3);
      expect(item.authorId, '214');
      expect(item.promotionLinkUrl, _landing);
    });

    test('promotion author = business (source_name), not the account', () {
      expect(feedItemFromJson(_promotionLikeOut()).authorName, '블록타운');
      expect(
        feedItemFromPromotionJson(_promotionOut(authorUserId: 214)).authorName,
        '블록타운',
      );
      final regular = feedItemFromJson({
        'id': 9,
        'feed_type': 'GENERAL',
        'source': 'APP',
        'source_name': '블록타운',
        'author_nickname': '업타운',
      });
      expect(regular.authorName, '업타운');
      expect(regular.category.label, '나눔·공유');
    });

    test('regular feeds are not promotions', () {
      final item = feedItemFromJson({'id': 9, 'feed_type': 'GENERAL'});
      expect(item.isPromotion, isFalse);
      expect(item.promotionId, isNull);
    });
  });

  group('api', () {
    test('fetchById(-2) → GET /promotions/2, never /feeds/-2', () async {
      final (api, adapter, _, _) = await _client((o) {
        if (o.path == '/promotions/2') return (200, _promotionOut());
        return (404, {'detail': 'Not Found'});
      });
      final item = await DioFeedRepository(api).fetchById('-2');
      expect(adapter.requests.map((r) => r.path), ['/promotions/2']);
      expect(item?.id, '-2');
      expect(item?.promotionLinkUrl, _landing);
    });

    test('cached likes copy: still GET /promotions/2, like state kept',
        () async {
      final (api, adapter, _, _) = await _client((o) {
        if (o.path == '/users/me/likes') {
          return (200, {'items': [_promotionLikeOut()]});
        }
        if (o.path == '/promotions/2') return (200, _promotionOut());
        return (404, {'detail': 'Not Found'});
      });
      final repo = DioFeedRepository(api);
      await repo.getMyLikes();
      final item = await repo.fetchById('-2');
      expect(
        adapter.requests.map((r) => r.path),
        ['/users/me/likes', '/promotions/2'],
      );
      expect(item?.isFavorite, isTrue);
      expect(item?.likeCount, 3);
    });

    test('ended promotion (404) → null, even with a cached copy', () async {
      final (api, adapter, _, _) = await _client((o) {
        if (o.path == '/users/me/likes') {
          return (200, {'items': [_promotionLikeOut()]});
        }
        return (404, {'detail': 'Not Found'});
      });
      final repo = DioFeedRepository(api);
      await repo.getMyLikes();
      expect(await repo.fetchById('-2'), isNull);
      expect(adapter.requests.last.path, '/promotions/2');
      expect(adapter.requests.map((r) => r.path), isNot(contains('/feeds/-2')));
    });

    test('promotion like/unlike → /feeds/-2/like', () async {
      final (api, adapter, _, _) = await _client(
        (o) => (200, {'feed_id': -2, 'is_liked': o.method == 'POST', 'like_count': 1}),
      );
      final repo = DioFeedRepository(api);
      final liked = await repo.toggleLike('-2', currentlyLiked: false);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/feeds/-2/like');
      expect(liked.isLiked, isTrue);
      await repo.toggleLike('-2', currentlyLiked: true);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/feeds/-2/like');
    });

    test('promotion chat → POST /chats/rooms with peer only', () async {
      final (api, adapter, tokens, refresher) = await _client(
        (_) => (
          200,
          {
            'id': 9,
            'feed_id': null,
            'user_a_id': 7,
            'user_b_id': 11,
            'peer_id': 11,
            'peer_nickname': '블록타운',
            'created_at': '2026-12-26T00:00:00Z',
          },
        ),
      );
      final repo = DioChatRepository(api, tokens, refresher);
      final room = await repo.createOrGetRoom(
        feedItemFromPromotionJson(_promotionOut(authorUserId: 11)),
      );
      expect(adapter.requests.single.path, '/chats/rooms');
      expect(adapter.requests.single.data, {'peer_id': 11});
      expect(room.id, '9');
    });
  });

  group('detail', () {
    Future<void> pumpDetail(
      WidgetTester tester,
      FeedItem item, {
      required List<Uri> launched,
    }) async {
      tester.view
        ..physicalSize = const Size(1080, 2340)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/detail',
        routes: [
          GoRoute(
            path: '/detail',
            builder: (_, _) => FeedDetailScreen(item: item),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(_Feeds()),
            currentUserIdProvider.overrideWithValue(null),
            mapTilesEnabledProvider.overrideWithValue(false),
            externalUrlLauncherProvider.overrideWithValue((uri) async {
              launched.add(uri);
              return true;
            }),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('채팅하기 + 지원 사이트 이동 → /go', (tester) async {
      final launched = <Uri>[];
      await pumpDetail(
        tester,
        feedItemFromPromotionJson(_promotionOut()),
        launched: launched,
      );

      expect(find.byKey(const ValueKey('detail-chat-cta')), findsOneWidget);
      expect(find.byKey(const ValueKey('detail-apply-cta')), findsOneWidget);
      expect(find.text('채팅하기'), findsOneWidget);
      expect(find.text('지원 사이트 이동'), findsOneWidget);
      final description = tester.widget<Text>(
        find.byKey(const ValueKey('detail-description')),
      );
      expect(description.data, contains('\n2. 실물 경매'));
      expect(description.maxLines, isNull);

      await tester.tap(find.byKey(const ValueKey('detail-apply-cta')));
      await tester.pump();
      expect(launched.single.toString(), _landing);
    });

    testWidgets('채팅하기 without advertiser → snackbar, no room',
        (tester) async {
      final launched = <Uri>[];
      await pumpDetail(
        tester,
        feedItemFromPromotionJson(_promotionOut()),
        launched: launched,
      );
      await tester.tap(find.byKey(const ValueKey('detail-chat-cta')));
      await tester.pump();
      expect(find.text('채팅 상담이 준비되지 않은 홍보예요.'), findsOneWidget);
      expect(launched, isEmpty);
    });

    testWidgets('no link → single 채팅하기', (tester) async {
      await pumpDetail(
        tester,
        feedItemFromPromotionJson({
          ..._promotionOut(authorUserId: 11),
          'landing_url': null,
          'target_url': null,
        }),
        launched: <Uri>[],
      );
      expect(find.byKey(const ValueKey('detail-chat-cta')), findsOneWidget);
      expect(find.byKey(const ValueKey('detail-apply-cta')), findsNothing);
      expect(find.text('지원 사이트 이동'), findsNothing);
    });

    testWidgets('badge_label 카테고리 · 홍보 파트너 프로필 (신뢰도 없음)',
        (tester) async {
      await pumpDetail(
        tester,
        feedItemFromJson(_promotionLikeOut()),
        launched: <Uri>[],
      );
      expect(find.text('나눔·공유'), findsNothing);
      expect(find.textContaining('나눔·공유'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('detail-category-line')))
            .data,
        startsWith('동네소식 · '),
      );
      final profile = find.byKey(const ValueKey('detail-promo-profile'));
      expect(profile, findsOneWidget);
      expect(
        find.descendant(of: profile, matching: find.text('홍보 파트너')),
        findsOneWidget,
      );
      expect(find.textContaining('°C'), findsNothing);
      expect(find.textContaining('인증'), findsNothing);
      expect(find.textContaining('신뢰도'), findsNothing);
    });

    testWidgets('상세 작성자 = business_name (광고주 닉네임 아님)', (tester) async {
      await pumpDetail(
        tester,
        feedItemFromJson(_promotionLikeOut()),
        launched: <Uri>[],
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('detail-promo-profile')),
          matching: find.text('블록타운'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('업타운'), findsNothing);
    });

    testWidgets('⋮ hides report/block for promotions', (tester) async {
      await pumpDetail(
        tester,
        feedItemFromPromotionJson(_promotionOut(authorUserId: 11)),
        launched: <Uri>[],
      );
      await tester.tap(find.byKey(const ValueKey('detail-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-share')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-report')), findsNothing);
      expect(find.byKey(const ValueKey('menu-block')), findsNothing);
    });
  });

  group('관심목록', () {
    Future<void> pumpFavorites(WidgetTester tester, _LikesRepo repo) async {
      final router = GoRouter(
        initialLocation: '/favorites',
        routes: [
          GoRoute(
            path: '/favorites',
            builder: (_, _) => const FavoritesScreen(),
          ),
          GoRoute(
            path: RouteNames.feedDetail,
            builder: (_, state) {
              final item = state.extra! as FeedItem;
              return Scaffold(
                body: Text('detail ${item.id} liked=${item.isFavorite}'),
              );
            },
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_SignedIn.new),
            feedRepositoryProvider.overrideWithValue(repo),
            mapTilesEnabledProvider.overrideWithValue(false),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('홍보 행: 배지 · 사업자명 · 가격 줄 없음', (tester) async {
      final row = feedItemFromJson(_promotionLikeOut());
      await pumpFavorites(tester, _LikesRepo(likes: [row]));

      expect(find.byKey(const ValueKey('my-like--2')), findsOneWidget);
      expect(find.byKey(const ValueKey('my-promo-badge--2')), findsOneWidget);
      expect(find.text('동네소식'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('my-feed-meta--2'))).data,
        startsWith('블록타운 · '),
      );
      expect(find.textContaining('업타운'), findsNothing);
      expect(find.text(row.title), findsOneWidget);
    });

    testWidgets('탭 → GET /promotions 확인 후 상세 (관심 유지)', (tester) async {
      final row = feedItemFromJson(_promotionLikeOut());
      final repo = _LikesRepo(
        likes: [row],
        promotion: feedItemFromPromotionJson(_promotionOut(authorUserId: 214)),
      );
      await pumpFavorites(tester, repo);

      await tester.tap(find.byKey(const ValueKey('my-like--2')));
      await tester.pumpAndSettle();
      expect(repo.fetched, ['-2']);
      expect(find.text('detail -2 liked=true'), findsOneWidget);
    });

    testWidgets('종료 홍보 → 안내 다이얼로그 · 관심 해제', (tester) async {
      final repo = _LikesRepo(likes: [feedItemFromJson(_promotionLikeOut())]);
      await pumpFavorites(tester, repo);

      await tester.tap(find.byKey(const ValueKey('my-like--2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('promo-ended-dialog')), findsOneWidget);
      expect(find.text('종료되었거나 노출이 중단된 홍보예요.'), findsOneWidget);
      expect(find.text('요청한 정보를 찾을 수 없습니다.'), findsNothing);
      expect(find.textContaining('detail'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('promo-ended-unlike')));
      await tester.pumpAndSettle();
      expect(repo.likeCalls.single, ('-2', true));
      expect(find.byKey(const ValueKey('my-like--2')), findsNothing);
    });

    testWidgets('종료 홍보 unlike 404 → 행 제거, 오류 없음', (tester) async {
      final repo = _LikesRepo(
        likes: [feedItemFromJson(_promotionLikeOut())],
        unlikeStatus: 404,
      );
      await pumpFavorites(tester, repo);

      await tester.tap(find.byKey(const ValueKey('my-like-heart--2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('my-like--2')), findsNothing);
      expect(find.text('요청한 정보를 찾을 수 없습니다.'), findsNothing);
    });
  });
}
