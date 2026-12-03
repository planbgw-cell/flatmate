import 'package:flatmate_app/app/routes/route_names.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/common_widgets/custom_bottom_navigation_bar.dart';
import 'package:flatmate_app/features/auth/data/repositories/mock_auth_repository.dart';
import 'package:flatmate_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flatmate_app/features/block_report/data/mock_block_report_repository.dart';
import 'package:flatmate_app/features/block_report/presentation/providers/blocked_users_provider.dart';
import 'package:flatmate_app/features/community/presentation/screens/community_screen.dart';
import 'package:flatmate_app/features/feed/data/mappers/feed_item_mapper.dart';
import 'package:flatmate_app/features/feed/data/repositories/mock_feed_repository.dart';
import 'package:flatmate_app/features/feed/domain/models/feed_item.dart';
import 'package:flatmate_app/features/feed/domain/repositories/feed_repository.dart';
import 'package:flatmate_app/features/feed/presentation/providers/feed_provider.dart';
import 'package:flatmate_app/features/feed/presentation/screens/feed_screen.dart';
import 'package:flatmate_app/features/location/domain/models/location_item.dart';
import 'package:flatmate_app/features/location/domain/repositories/location_repository.dart';
import 'package:flatmate_app/features/location/presentation/providers/location_provider.dart';
import 'package:flatmate_app/features/main_navigation/presentation/main_navigation_screen.dart';
import 'package:flatmate_app/features/map_around/domain/map_feed_group.dart';
import 'package:flatmate_app/features/map_around/presentation/providers/map_around_provider.dart';
import 'package:flatmate_app/features/map_around/presentation/screens/map_around_screen.dart';
import 'package:flatmate_app/features/post_create/presentation/providers/create_post_provider.dart';
import 'package:flutter/material.dart';
import 'package:flatmate_app/features/map_around/presentation/widgets/map_around_test_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

FeedItem _item(
  String id, {
  double? lat,
  double? lng,
  String author = '21',
  String neighborhood = '야탑동',
  FeedCategory category = FeedCategory.market,
  String price = '15,000원',
}) =>
    FeedItem(
      id: id,
      title: '글 $id',
      neighborhood: neighborhood,
      postedAt: DateTime(2026, 10, 24),
      priceOrCondition: price,
      thumbnailUrl: '',
      likeCount: 0,
      chatCount: 0,
      category: category,
      badges: const [],
      isBumped: false,
      authorId: author,
      latitude: lat,
      longitude: lng,
    );

/// Records `fetchFeeds` calls; answers per category.
class _Feeds extends MockFeedRepository {
  _Feeds({this.around = const []});

  List<FeedItem> around;
  List<FeedItem> community = const [];
  final calls = <({String category, LocationItem? location, double radiusKm, int pageSize})>[];
  FeedItem? created;

  @override
  Future<List<FeedItem>> fetchFeeds({
    required int page,
    int pageSize = 10,
    String category = 'all',
    LocationItem? location,
    double radiusKm = 3,
    FeedSort sort = FeedSort.latest,
  }) async {
    calls.add((
      category: category,
      location: location,
      radiusKm: radiusKm,
      pageSize: pageSize,
    ));
    if (page > 1) return const [];
    return category == FeedCategory.community.name ? community : around;
  }

  final scopedCalls = <({
    String category,
    int locationId,
    PublicScope scope,
    LocationItem? origin,
    FeedSort sort,
  })>[];
  List<FeedItem> zone = const [];

  @override
  Future<List<FeedItem>> fetchScopedFeeds({
    required String category,
    required int locationId,
    PublicScope scope = PublicScope.sigungu,
    LocationItem? origin,
    FeedSort sort = FeedSort.latest,
    int page = 1,
    int pageSize = 20,
  }) async {
    scopedCalls.add((
      category: category,
      locationId: locationId,
      scope: scope,
      origin: origin,
      sort: sort,
    ));
    if (page > 1) return const [];
    return scope == PublicScope.zone ? zone : community;
  }

  @override
  Future<FeedItem> createPost(FeedItem item, {LocationItem? location}) async {
    created = item;
    return item;
  }
}

/// Reverse-geo stand-in: local dong ids resolve to [resolved] (default: server
/// dong 15, 경기도).
class _Locations implements LocationRepository {
  _Locations({this.resolved = _yatapServer});

  final LocationItem? resolved;
  final reverseGeoCalls = <(double, double)>[];

  @override
  Future<List<LocationItem>> search(String query) async => const [];

  @override
  Future<LocationItem?> getReverseGeo(double lat, double lng) async {
    reverseGeoCalls.add((lat, lng));
    return resolved;
  }
}

const _yatapServer = LocationItem(
  id: '15',
  cityName: '경기도',
  districtName: '성남시 분당구',
  dongName: '야탑1동',
  latitude: 37.41205,
  longitude: 127.13027,
);

const _yatap = LocationItem(
  id: '15',
  cityName: '성남시',
  districtName: '분당구',
  dongName: '야탑1동',
  latitude: 37.41205,
  longitude: 127.13027,
);

List<Override> _overrides(
  _Feeds feeds, {
  String? userId,
  _Locations? locations,
}) =>
    [
      feedRepositoryProvider.overrideWithValue(feeds),
      currentUserIdProvider.overrideWithValue(userId),
      mapTilesEnabledProvider.overrideWithValue(false),
      locationRepositoryProvider.overrideWithValue(locations ?? _Locations()),
    ];

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('map grouping', () {
    test('FeedOut lat / lng map onto FeedItem', () {
      final item = feedItemFromJson({
        'id': 9,
        'feed_type': 'GENERAL',
        'title': '책상',
        'lat': 37.41205313694714,
        'lng': 127.13027133504737,
        'published_at': '2026-10-24T00:00:00Z',
      });
      expect(item.latitude, closeTo(37.41205, 1e-5));
      expect(item.longitude, closeTo(127.13027, 1e-5));
      expect(feedItemFromJson({'id': 1, 'title': 'x'}).latitude, isNull);
    });

    test('same position → one group; mock posts fall back to the dong', () {
      final groups = groupFeedsByPosition([
        _item('1', lat: 37.412053, lng: 127.130271),
        _item('2', lat: 37.4120531, lng: 127.1302712),
        _item('3', lat: 37.4150, lng: 127.1330),
        _item('4', neighborhood: '정자동'),
        _item('5', neighborhood: '어딘가동'),
      ]);
      expect(groups.map((g) => g.id), ['1', '3', '4']);
      expect(groups.first.items.map((e) => e.id), ['1', '2']);
      final jeongja = locationForNeighborhood('정자동')!;
      expect(groups.last.latitude, jeongja.latitude);
    });

    test('marker label: short price or the category name', () {
      expect(markerLabel(_item('1')), '15,000원');
      expect(markerLabel(_item('1', price: '보증금 1,000 / 월세 50')), '보증금 1,00…');
      expect(
        markerLabel(_item('1', price: '', category: FeedCategory.community)),
        '축제·나들이',
      );
    });
  });

  group('mapAroundProvider', () {
    test('loads 3 km around the dong; searchAt / select / blocked', () async {
      final feeds = _Feeds(around: [
        _item('1', lat: 37.41205, lng: 127.13027),
        _item('2', lat: 37.41205, lng: 127.13027),
        _item('3', lat: 37.415, lng: 127.133, author: '99'),
        _item('4', lat: 37.410, lng: 127.128),
      ]);
      final blocks = MockBlockReportRepository();
      await blocks.blockUser('99');
      final container = ProviderContainer(
        overrides: [
          ..._overrides(feeds, userId: '7'),
          blockReportRepositoryProvider.overrideWithValue(blocks),
        ],
      );
      addTearDown(container.dispose);
      container.read(currentLocationProvider.notifier).state = _yatap;

      var state = await container.read(mapAroundProvider.future);
      final call = feeds.calls.single;
      expect(call.location?.latitude, _yatap.latitude);
      expect(call.location?.longitude, _yatap.longitude);
      expect(call.radiusKm, 3);
      expect(call.pageSize, 100);
      expect(call.category, 'all');
      expect(state.items.map((e) => e.id), ['1', '2', '4'], reason: '99 blocked');
      expect(state.groups.map((g) => g.id), ['1', '4']);
      expect(state.selectedId, '1');

      final notifier = container.read(mapAroundProvider.notifier);
      notifier.select(state.groups.last);
      state = container.read(mapAroundProvider).value!;
      expect(state.items.map((e) => e.id), ['4', '1', '2']);
      expect(state.selectedId, '4');
      expect(state.selectedGroup?.id, '4');

      notifier.selectFeed('2');
      expect(container.read(mapAroundProvider).value!.selectedGroup?.id, '1');

      await notifier.searchAt(37.40, 127.12);
      state = container.read(mapAroundProvider).value!;
      expect(feeds.calls.last.location?.latitude, 37.40);
      expect(feeds.calls.last.location?.longitude, 127.12);
      expect(state.centerLat, 37.40);
    });
  });

  test('동네소식 post: LOCAL_NEWS with an empty extra_meta', () async {
    final feeds = _Feeds();
    final container = ProviderContainer(
      overrides: [
        ..._overrides(feeds),
        tokenStorageProvider.overrideWithValue(TokenStorage()),
        authRepositoryProvider.overrideWithValue(MockAuthRepository()),
      ],
    );
    addTearDown(container.dispose);

    await container.read(createPostProvider.notifier).submit(
          const CreatePostDraft(
            kind: CreatePostKind.community,
            title: '야탑역 앞 붕어빵 트럭',
            description: '오늘부터 저녁 6시에 와요.',
          ),
        );
    final item = feeds.created!;
    expect(item.category, FeedCategory.community);
    final body = feedCreateToJson(item, location: _yatap);
    expect(body['feed_type'], 'LOCAL_NEWS');
    expect(body['extra_meta'], isEmpty);
    expect(container.read(feedMutationTickProvider), 1);
  });

  testWidgets('bottom tabs: 5 labels; FAB only on 홈', (tester) async {
    String? pushed;
    Widget page(String name) => Scaffold(body: Text('page-$name'));
    final router = GoRouter(
      initialLocation: RouteNames.home,
      routes: [
        GoRoute(
          path: RouteNames.postCreateCommunity,
          builder: (_, _) {
            pushed = RouteNames.postCreateCommunity;
            return page('community-form');
          },
        ),
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => MainNavigationScreen(navigationShell: shell),
          branches: [
            for (final path in [
              RouteNames.home,
              RouteNames.around,
              RouteNames.favorites,
              RouteNames.chat,
              RouteNames.myPage,
            ])
              StatefulShellBranch(
                routes: [GoRoute(path: path, builder: (_, _) => page(path))],
              ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(
      CustomBottomNavigationBar.items.map((e) => e.label),
      ['홈', '동네지도', '관심목록', '채팅', '마이플랫'],
    );
    for (final label in ['홈', '동네지도', '관심목록', '채팅', '마이플랫']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('write-fab')), findsOneWidget);

    final expectations = {
      'tab-around': (RouteNames.around, false),
      'tab-favorites': (RouteNames.favorites, false),
      'tab-chat': (RouteNames.chat, false),
      'tab-my': (RouteNames.myPage, false),
    };
    for (final MapEntry(key: key, value: (path, fab)) in expectations.entries) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(find.text('page-$path'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('write-fab')),
        fab ? findsOneWidget : findsNothing,
        reason: key,
      );
    }

    // Home FAB opens the compose sheet (동네소식 is one of the actions).
    await tester.tap(find.byKey(const ValueKey('tab-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('write-fab')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('write-fab')));
    await tester.pumpAndSettle();
    expect(find.text('무엇을 올릴까요?'), findsOneWidget);
    expect(find.text('축제·나들이 쓰기'), findsOneWidget);
    await tester.tap(find.text('축제·나들이 쓰기'));
    await tester.pumpAndSettle();
    expect(pushed, RouteNames.postCreateCommunity);
    expect(find.text('page-community-form'), findsOneWidget);
  });

  Future<void> pumpMap(WidgetTester tester, _Feeds feeds) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: RouteNames.around,
      routes: [
        GoRoute(
          path: RouteNames.around,
          builder: (_, _) => const MapAroundScreen(),
        ),
        GoRoute(
          path: RouteNames.feedDetail,
          builder: (_, state) =>
              Scaffold(body: Text('detail ${(state.extra! as FeedItem).id}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._overrides(feeds),
          currentLocationProvider.overrideWith((ref) => _yatap),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('map: marker tap puts its card first (selected) → detail',
      (tester) async {
    await pumpMap(
      tester,
      _Feeds(around: [
        _item('1', lat: 37.41205, lng: 127.13027),
        _item('2', lat: 37.41205, lng: 127.13027),
        _item('3', lat: 37.4135, lng: 127.1320, price: '9,000원'),
      ]),
    );

    expect(find.text('동네지도 · 야탑1동'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-category-icon-bar')), findsOneWidget);

    // Zoom past cluster threshold so individual feed pins render.
    final map = tester.widget<MapAroundTestSurface>(
      find.byKey(const ValueKey('map-around')),
    );
    map.move(map.centerLat, map.centerLng, 15);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-marker-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-marker-3')), findsOneWidget);
    expect(find.text('2건'), findsOneWidget);
    expect(find.text('9,000원'), findsWidgets);
    expect(find.byKey(const ValueKey('map-card-1')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('map-marker-3')),
        matching: find.text('9,000원'),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MapAroundScreen)),
    );
    final state = container.read(mapAroundProvider).value!;
    expect(state.items.first.id, '3');
    expect(state.selectedId, '3');
    final card = find.byKey(const ValueKey('map-card-3'));
    expect(card, findsOneWidget);
    expect(
      tester.getCenter(card).dx,
      closeTo(tester.getCenter(find.byType(MapAroundScreen)).dx, 40),
    );

    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text('detail 3'), findsOneWidget);
  });

  testWidgets('map: no posts → empty card', (tester) async {
    await pumpMap(tester, _Feeds());
    expect(find.text('주변 3km 안에 게시글이 없어요.'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-recenter')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-research')), findsNothing);
  });

  testWidgets(
      '동네소식: [우리 동네] default (sigungu, reverse-geo dong id), '
      'then cards', (tester) async {
    final feeds = _Feeds();
    final locations = _Locations();
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(feeds, locations: locations),
        child: const MaterialApp(home: CommunityScreen()),
      ),
    );
    await tester.pumpAndSettle();
    // Guest default dong (loc-sinchon) is not a server id → reverse-geo.
    expect(locations.reverseGeoCalls, [
      (kDefaultLocation.latitude, kDefaultLocation.longitude),
    ]);
    expect(
      feeds.scopedCalls.map((c) => (c.category, c.locationId, c.scope)),
      [(FeedCategory.community.name, 15, PublicScope.sigungu)],
    );
    expect(feeds.scopedCalls.single.origin, isNull);
    expect(feeds.calls, isEmpty, reason: 'no lat/lng radius query');
    final sigungu = tester.widget<ChoiceChip>(
      find.descendant(
        of: find.byKey(const ValueKey('community-scope-sigungu')),
        matching: find.byType(ChoiceChip),
      ),
    );
    expect(sigungu.selected, isTrue);
    expect(find.byKey(const ValueKey('community-empty')), findsOneWidget);

    feeds.community = [
      _item('8', category: FeedCategory.community, price: ''),
    ];
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CommunityScreen)),
    );
    container.read(feedMutationTickProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('글 8'), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-price-8')), findsNothing);
  });

  testWidgets('동네소식: [우리 권역 축제] → zone query + 권역·지역 뱃지',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final festival = feedItemFromJson({
      'id': 301,
      'feed_type': 'LOCAL_NEWS',
      'source': 'TOUR_API',
      'is_public_data': true,
      'source_name': '한국관광공사',
      'title': '[축제] 자라섬 재즈페스티벌',
      'address': '경기도 가평군 가평읍 달전리 1-1 (자라섬)',
      'lat': 37.8195,
      'lng': 127.5208,
      'extra_meta': {
        'category': 'FESTIVAL',
        'event_start_date': '2026-11-14',
        'event_end_date': '2026-11-16',
      },
      'published_at': '2026-11-10T00:00:00Z',
    });
    final feeds = _Feeds()..zone = [festival];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._overrides(feeds),
          currentLocationProvider.overrideWith((ref) => _yatap),
        ],
        child: const MaterialApp(home: CommunityScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (feeds.scopedCalls.single.locationId, feeds.scopedCalls.single.scope),
      (15, PublicScope.sigungu),
    );

    await tester.tap(find.byKey(const ValueKey('community-scope-zone')));
    await tester.pumpAndSettle();
    expect(
      (feeds.scopedCalls.last.locationId, feeds.scopedCalls.last.scope),
      (15, PublicScope.zone),
    );
    final region = find.byKey(const ValueKey('festival-region-301'));
    expect(region, findsOneWidget);
    expect(
      find.descendant(of: region, matching: find.text('수도권 축제')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: region, matching: find.text('경기 가평군')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('festival-badge-301')), findsNothing);
    expect(find.text('자라섬 재즈페스티벌'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('community-scope-sigungu')));
    await tester.pumpAndSettle();
    expect(feeds.scopedCalls.last.scope, PublicScope.sigungu);
    expect(find.byKey(const ValueKey('community-empty')), findsOneWidget);
  });

  group('home [룸메·주거] · [일자리·알바] · [나눔·공유] · [축제·나들이] → 권역 조회', () {
    test('housing chip: zone by reverse-geo dong id + origin · sort; '
        '[전체]: radius', () async {
      final feeds = _Feeds()..zone = [_item('60', category: FeedCategory.housing)];
      final locations = _Locations();
      final container = ProviderContainer(
        overrides: _overrides(feeds, locations: locations),
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.housing.name;
      container.read(feedSortProvider.notifier).state = FeedSort.distance;

      final state = await container.read(feedListProvider.future);
      expect(state.items.map((e) => e.id), ['60']);
      expect(feeds.calls, isEmpty, reason: 'no lat/lng radius query');
      final call = feeds.scopedCalls.single;
      expect(call.category, FeedCategory.housing.name);
      expect(call.locationId, 15, reason: 'guest dong → reverse-geo id');
      expect(call.scope, PublicScope.zone);
      expect(call.sort, FeedSort.distance);
      expect(call.origin?.latitude, kDefaultLocation.latitude);
      expect(locations.reverseGeoCalls, hasLength(1));

      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.all.name;
      await container.read(feedListProvider.future);
      expect(feeds.scopedCalls, hasLength(1));
      expect(feeds.calls.single.category, FeedCategory.all.name);
      expect(feeds.calls.single.radiusKm, 3);
    });

    test('job chip: zone scoped fetch (not radius)', () async {
      final feeds = _Feeds()..zone = [_item('70', category: FeedCategory.job)];
      final locations = _Locations();
      final container = ProviderContainer(
        overrides: _overrides(feeds, locations: locations),
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.job.name;
      container.read(feedSortProvider.notifier).state = FeedSort.distance;

      final state = await container.read(feedListProvider.future);
      expect(state.items.map((e) => e.id), ['70']);
      expect(feeds.calls, isEmpty);
      final call = feeds.scopedCalls.single;
      expect(call.category, FeedCategory.job.name);
      expect(call.locationId, 15);
      expect(call.scope, PublicScope.zone);
      expect(call.sort, FeedSort.distance);
      expect(call.origin?.latitude, kDefaultLocation.latitude);
    });

    test('market chip: zone scoped fetch (not radius)', () async {
      final feeds = _Feeds()
        ..zone = [_item('80', category: FeedCategory.market)];
      final locations = _Locations();
      final container = ProviderContainer(
        overrides: _overrides(feeds, locations: locations),
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.market.name;
      container.read(feedSortProvider.notifier).state = FeedSort.distance;

      final state = await container.read(feedListProvider.future);
      expect(state.items.map((e) => e.id), ['80']);
      expect(feeds.calls, isEmpty);
      final call = feeds.scopedCalls.single;
      expect(call.category, FeedCategory.market.name);
      expect(call.locationId, 15);
      expect(call.scope, PublicScope.zone);
      expect(call.sort, FeedSort.distance);
    });

    test('numeric dong id is used as is (no reverse-geo)', () async {
      final feeds = _Feeds();
      final locations = _Locations();
      final container = ProviderContainer(
        overrides: [
          ..._overrides(feeds, locations: locations),
          currentLocationProvider.overrideWith((ref) => _yatap),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.housing.name;
      await container.read(feedListProvider.future);
      expect(feeds.scopedCalls.single.locationId, 15);
      expect(feeds.scopedCalls.single.origin?.id, '15');
      expect(locations.reverseGeoCalls, isEmpty);
    });

    test('no server dong → falls back to the radius query', () async {
      final feeds = _Feeds();
      final container = ProviderContainer(
        overrides: _overrides(feeds, locations: _Locations(resolved: null)),
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.housing.name;
      await container.read(feedListProvider.future);
      expect(feeds.scopedCalls, isEmpty);
      expect(feeds.calls.single.category, FeedCategory.housing.name);
    });

    testWidgets('home caption: 수도권(서울·인천·경기) 공공 주거 공고', (tester) async {
      final feeds = _Feeds();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._overrides(feeds),
            selectedCategoryProvider
                .overrideWith((ref) => FeedCategory.housing.name),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('feed-zone-caption'))).data,
        '수도권(서울·인천·경기) 공공 주거 공고를 함께 보여드려요',
      );
      expect(feeds.scopedCalls.single.scope, PublicScope.zone);

      final container =
          ProviderScope.containerOf(tester.element(find.byType(FeedScreen)));
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.all.name;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-zone-caption')), findsNothing);
    });

    testWidgets('home caption: 공공 일자리를 함께 보여드려요', (tester) async {
      final feeds = _Feeds();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._overrides(feeds),
            selectedCategoryProvider
                .overrideWith((ref) => FeedCategory.job.name),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('feed-zone-caption'))).data,
        '수도권(서울·인천·경기) 공공 일자리를 함께 보여드려요',
      );
      expect(feeds.scopedCalls.single.scope, PublicScope.zone);
      expect(feeds.scopedCalls.single.category, FeedCategory.job.name);
    });

    testWidgets('home caption: 공공 나눔·재활용 시설을 함께 보여드려요',
        (tester) async {
      final feeds = _Feeds();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._overrides(feeds),
            selectedCategoryProvider
                .overrideWith((ref) => FeedCategory.market.name),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('feed-zone-caption'))).data,
        '수도권(서울·인천·경기) 공공 나눔·재활용 시설을 함께 보여드려요',
      );
      expect(feeds.scopedCalls.single.scope, PublicScope.zone);
      expect(feeds.scopedCalls.single.category, FeedCategory.market.name);
    });

    test('community chip: zone scoped fetch (not radius)', () async {
      final feeds = _Feeds()
        ..zone = [_item('90', category: FeedCategory.community)];
      final locations = _Locations();
      final container = ProviderContainer(
        overrides: _overrides(feeds, locations: locations),
      );
      addTearDown(container.dispose);
      container.read(selectedCategoryProvider.notifier).state =
          FeedCategory.community.name;

      final state = await container.read(feedListProvider.future);
      expect(state.items.map((e) => e.id), ['90']);
      expect(feeds.calls, isEmpty);
      final call = feeds.scopedCalls.single;
      expect(call.category, FeedCategory.community.name);
      expect(call.locationId, 15);
      expect(call.scope, PublicScope.zone);
    });

    testWidgets('home caption: 내 권역 전체 축제·나들이 소식을 모아봤어요',
        (tester) async {
      final feeds = _Feeds();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._overrides(feeds),
            selectedCategoryProvider
                .overrideWith((ref) => FeedCategory.community.name),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('feed-zone-caption'))).data,
        '내 권역 전체 축제·나들이 소식을 모아봤어요',
      );
      expect(feeds.scopedCalls.single.scope, PublicScope.zone);
      expect(feeds.scopedCalls.single.category, FeedCategory.community.name);
      expect(find.text('룸메·주거'), findsOneWidget);
      expect(find.text('축제·나들이'), findsWidgets);
    });
  });

  test('new posts carry the server dong id (location_id)', () {
    final item = _item('1');
    expect(feedCreateToJson(item, location: _yatap)['location_id'], 15);
    expect(
      feedCreateToJson(item, location: kDefaultLocation)
          .containsKey('location_id'),
      isFalse,
      reason: 'mock dong id',
    );
  });
}
