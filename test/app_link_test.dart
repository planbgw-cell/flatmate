import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flatmate_app/app/app.dart';
import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_refresher.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/di/injection.dart';
import 'package:flatmate_app/core/network/api_client.dart';
import 'package:flatmate_app/core/push/push_inbox.dart';
import 'package:flatmate_app/core/push/push_target.dart';
import 'package:flatmate_app/features/feed/data/repositories/dio_feed_repository.dart';
import 'package:flatmate_app/features/feed/data/repositories/mock_feed_repository.dart';
import 'package:flatmate_app/features/feed/domain/models/feed_item.dart';
import 'package:flatmate_app/features/feed/presentation/feed_actions.dart';
import 'package:flatmate_app/features/feed/presentation/pages/feed_detail_page.dart';
import 'package:flatmate_app/features/feed/presentation/providers/feed_provider.dart';
import 'package:flatmate_app/features/feed/presentation/screens/feed_screen.dart';
import 'package:flatmate_app/features/map_around/presentation/providers/map_around_provider.dart';
import 'package:flatmate_app/features/splash/presentation/screens/splash_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_push_inbox_store.dart';

/// Every request → 404, recorded.
class _NotFoundAdapter implements HttpClientAdapter {
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.path);
    return ResponseBody.fromString(
      jsonEncode({'detail': 'Not Found'}),
      404,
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

/// Mock home feed; details come from [detail] when set.
class _Feeds extends MockFeedRepository {
  _Feeds({this.detail});

  final DioFeedRepository? detail;
  final fetched = <String>[];

  @override
  Future<FeedItem?> fetchById(String id) async {
    fetched.add(id);
    if (detail != null) return detail!.fetchById(id);
    return FeedItem(
      id: id,
      title: '링크 글 $id',
      neighborhood: '정자동',
      postedAt: DateTime(2026, 12, 1),
      priceOrCondition: '',
      thumbnailUrl: '',
      likeCount: 0,
      chatCount: 0,
      category: FeedCategory.market,
      badges: const [],
      isBumped: false,
    );
  }
}

void main() {
  group('PushTarget.fromUri', () {
    String? route(String url) => PushTarget.fromUri(Uri.parse(url))?.route;

    test('/feed, /feeds → feed detail; /promo → promotion detail', () {
      expect(route('https://flatmate.kr/feed/15'), '/feed/detail/15');
      expect(route('https://flatmate.kr/feeds/15'), '/feed/detail/15');
      expect(route('https://flatmate.kr/promo/2'), '/feed/detail/-2');
      expect(route('https://flatmate.kr/feeds/15/?utm=kakao'),
          '/feed/detail/15');
    });

    test('data round trips through parse (handleOpen)', () {
      final target = PushTarget.fromUri(Uri.parse('https://flatmate.kr/promo/2'));
      expect(PushTarget.parse(target!.data), target);
    });

    test('other id / path / host / scheme → null', () {
      for (final url in [
        'https://flatmate.kr/',
        'https://flatmate.kr/feeds/',
        'https://flatmate.kr/feeds/abc',
        'https://flatmate.kr/feeds/0',
        'https://flatmate.kr/feeds/-2',
        'https://flatmate.kr/feeds/0x10',
        'https://flatmate.kr/feed/detail/15',
        'https://flatmate.kr/terms/1',
        'https://example.com/feeds/15',
        'http://flatmate.kr/feeds/15',
        'flatmate://share/feed/15',
        '/feed/15',
      ]) {
        expect(route(url), isNull, reason: url);
      }
    });
  });

  group('FlatmateApp', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await configureDependencies();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Starts the app, launched by [link] (null = launcher icon).
    Future<void> launch(
      WidgetTester tester,
      _Feeds feeds, {
      String? link,
    }) async {
      if (link != null) {
        tester.binding.platformDispatcher.defaultRouteNameTestValue = link;
        addTearDown(
          tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(feeds),
            mapTilesEnabledProvider.overrideWithValue(false),
            pushInboxStoreProvider.overrideWithValue(MemoryPushInboxStore()),
          ],
          child: const FlatmateApp(),
        ),
      );
      await tester.pump();
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(FeedDetailPage), findsNothing);
      await tester.pump(const Duration(milliseconds: 1800));
      await settle(tester);
    }

    /// Link delivered to the running app (Android `onNewIntent`).
    Future<void> openWhileRunning(WidgetTester tester, String link) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
          MethodCall('pushRouteInformation', {'location': link, 'state': null}),
        ),
        (_) {},
      );
      await settle(tester);
    }

    testWidgets('cold start: splash → home → detail, back → home',
        (tester) async {
      final feeds = _Feeds();
      await launch(tester, feeds, link: 'https://flatmate.kr/feeds/15');
      expect(feeds.fetched, ['15']);
      expect(find.text('링크 글 15'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(FeedDetailPage), findsNothing);
      expect(find.byType(FeedScreen), findsOneWidget);
    });

    testWidgets('cold start with an unknown link → home', (tester) async {
      final feeds = _Feeds();
      await launch(tester, feeds, link: 'https://flatmate.kr/feeds/abc');
      expect(feeds.fetched, isEmpty);
      expect(find.byType(FeedScreen), findsOneWidget);
    });

    testWidgets('while running: pushed once on the current screen',
        (tester) async {
      final feeds = _Feeds();
      await launch(tester, feeds);
      expect(find.byType(FeedScreen), findsOneWidget);

      await openWhileRunning(tester, 'https://flatmate.kr/feed/7');
      expect(feeds.fetched, ['7']);
      expect(find.text('링크 글 7'), findsOneWidget);

      await openWhileRunning(tester, 'https://flatmate.kr/feeds/abc');
      expect(feeds.fetched, ['7']);
      expect(find.text('링크 글 7'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(FeedDetailPage), findsNothing);
      expect(find.byType(FeedScreen), findsOneWidget);
    });

    testWidgets('/promo/2 → only GET /promotions/2, ended message on 404',
        (tester) async {
      final adapter = _NotFoundAdapter();
      final tokens = TokenStorage();
      final api = ApiClient(
        tokens: tokens,
        refresher: TokenRefresher(tokens: tokens, baseUrl: _config.apiBaseUrl)
          ..dio.httpClientAdapter = adapter,
        config: _config,
      )..dio.httpClientAdapter = adapter;
      final feeds = _Feeds(detail: DioFeedRepository(api));
      await launch(tester, feeds);

      await openWhileRunning(tester, 'https://flatmate.kr/promo/2');
      expect(feeds.fetched, ['-2']);
      expect(adapter.paths, ['/promotions/2']);
      expect(find.text(promotionEndedMessage), findsOneWidget);
    });
  });
}
