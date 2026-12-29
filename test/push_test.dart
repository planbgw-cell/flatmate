import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flatmate_app/app/config/app_config.dart';
import 'package:flatmate_app/core/auth/token_refresher.dart';
import 'package:flatmate_app/core/auth/token_storage.dart';
import 'package:flatmate_app/core/network/api_client.dart';
import 'package:flatmate_app/core/push/push_controller.dart';
import 'package:flatmate_app/core/push/push_inbox.dart';
import 'package:flatmate_app/core/push/push_messaging.dart';
import 'package:flatmate_app/core/push/push_target.dart';
import 'package:flatmate_app/core/push/push_token_repository.dart';
import 'package:flatmate_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flatmate_app/features/feed/data/repositories/dio_feed_repository.dart';
import 'package:flatmate_app/features/feed/presentation/feed_actions.dart';
import 'package:flatmate_app/features/feed/presentation/pages/feed_detail_page.dart';
import 'package:flatmate_app/features/feed/presentation/providers/feed_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_push_inbox_store.dart';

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

Future<(ApiClient, _FakeAdapter)> _client(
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
  return (api, adapter);
}

class _FakeMessaging implements PushMessaging {
  _FakeMessaging({this.available = true, this.initial});

  final bool available;
  bool permission = true;
  final PushMessage? initial;
  String? token = 'fcm-token-1';
  int permissionRequests = 0;
  final shown = <PushMessage>[];
  final tokenRefresh = StreamController<String>.broadcast();
  final foreground = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();

  @override
  Future<bool> init() async => available;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  String get platform => 'android';

  @override
  Stream<String> get onTokenRefresh => tokenRefresh.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => foreground.stream;

  @override
  Stream<PushMessage> get onOpened => opened.stream;

  @override
  Future<PushMessage?> initialOpenMessage() async => initial;

  @override
  Future<void> showLocal(PushMessage message) async => shown.add(message);
}

class _FakeTokens implements PushTokenRepository {
  final registered = <(String, String)>[];
  final released = <String>[];
  bool failRelease = false;

  @override
  Future<void> register(String token, {required String platform}) async {
    registered.add((token, platform));
  }

  @override
  Future<void> release(String token) async {
    released.add(token);
    if (failRelease) throw Exception('offline');
  }
}

final _user = StateProvider<String?>((ref) => '7');

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('PushTarget', () {
    test('FEED string / number id → /feed/detail/{id}', () {
      expect(
        PushTarget.parse({'target_type': 'FEED', 'target_id': '15'})?.route,
        '/feed/detail/15',
      );
      expect(
        PushTarget.parse({'target_type': 'FEED', 'target_id': 15})?.route,
        '/feed/detail/15',
      );
    });

    test('PROMOTION → /feed/detail/-{id} (promotion detail)', () {
      final target =
          PushTarget.parse({'target_type': 'PROMOTION', 'target_id': '2'});
      expect(target, const PushTarget(PushTargetType.promotion, 2));
      expect(target?.route, '/feed/detail/-2');
      expect(
        PushTarget.parse({'target_type': 'promotion', 'target_id': '2'}),
        target,
      );
    });

    test('CHAT → /chat/room/{room_id}, NOTICE → /notice/{id}', () {
      expect(
        PushTarget.parse({'target_type': 'CHAT', 'room_id': 'r1'})?.route,
        '/chat/room/r1',
      );
      expect(
        PushTarget.parse({'target_type': 'chat', 'target_id': '9'})?.route,
        '/chat/room/9',
      );
      expect(
        PushTarget.parse({'target_type': 'NOTICE', 'target_id': 3})?.route,
        '/notice/3',
      );
    });

    test('invalid type / id → null', () {
      for (final data in [
        {'target_type': 'ETC', 'target_id': '1'},
        {'target_type': 'CHAT', 'room_id': ' '},
        {'target_type': 'CHAT', 'target_id': '0'},
        {'target_type': 'NOTICE', 'target_id': '0'},
        {'target_type': 'FEED', 'target_id': '0'},
        {'target_type': 'PROMOTION', 'target_id': '-2'},
        {'target_type': 'FEED', 'target_id': 'abc'},
        {'target_type': 'FEED'},
        {'target_id': '3'},
        <String, dynamic>{},
      ]) {
        expect(PushTarget.parse(data), isNull, reason: '$data');
      }
    });

    test('local notification payload round trip', () {
      final payload = PushTarget.encodePayload(
        {'target_type': 'PROMOTION', 'target_id': '2'},
      );
      expect(
        PushTarget.parsePayload(payload),
        const PushTarget(PushTargetType.promotion, 2),
      );
      expect(PushTarget.parsePayload(null), isNull);
      expect(PushTarget.parsePayload('not json'), isNull);
      expect(PushTarget.parsePayload('[1]'), isNull);
    });
  });

  group('PushTokenRepository', () {
    test('register → POST /devices/push-token {fcm_token, platform}', () async {
      final (api, adapter) = await _client((_) => (200, {'ok': true}));
      await PushTokenRepository(api).register('tok', platform: 'android');
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/devices/push-token');
      expect(req.data, {'fcm_token': 'tok', 'platform': 'android'});
    });

    test('release → DELETE /devices/push-token {fcm_token}', () async {
      final (api, adapter) = await _client((_) => (200, {'ok': true}));
      await PushTokenRepository(api).release('tok');
      final req = adapter.requests.single;
      expect(req.method, 'DELETE');
      expect(req.path, '/devices/push-token');
      expect(req.data, {'fcm_token': 'tok'});
    });
  });

  group('PushController', () {
    late _FakeMessaging messaging;
    late _FakeTokens tokens;

    late MemoryPushInboxStore inbox;

    ProviderContainer start({_FakeMessaging? fake}) {
      messaging = fake ?? _FakeMessaging();
      tokens = _FakeTokens();
      inbox = MemoryPushInboxStore();
      final container = ProviderContainer(
        overrides: [
          pushMessagingProvider.overrideWithValue(messaging),
          pushTokenRepositoryProvider.overrideWithValue(tokens),
          pushInboxStoreProvider.overrideWithValue(inbox),
          currentUserIdProvider.overrideWith((ref) => ref.watch(_user)),
        ],
      );
      addTearDown(container.dispose);
      container.listen(pushControllerProvider, (_, _) {});
      return container;
    }

    test('signed in → permission + token registered once', () async {
      final c = start();
      await pumpEventQueue();
      expect(c.read(pushControllerProvider), isTrue);
      expect(messaging.permissionRequests, 1);
      expect(tokens.registered, [('fcm-token-1', 'android')]);
    });

    test('logout → release (failure swallowed), login → register again',
        () async {
      final c = start();
      await pumpEventQueue();
      tokens.failRelease = true;
      c.read(_user.notifier).state = null;
      await pumpEventQueue();
      expect(tokens.released, ['fcm-token-1']);

      c.read(_user.notifier).state = '8';
      await pumpEventQueue();
      expect(tokens.registered.length, 2);
    });

    test('signed out → nothing registered', () async {
      final c = start();
      c.read(_user.notifier).state = null;
      await pumpEventQueue();
      expect(tokens.registered, isEmpty);
      expect(tokens.released, isEmpty);
    });

    test('token refresh → registers the new token', () async {
      start();
      await pumpEventQueue();
      messaging.tokenRefresh.add('fcm-token-2');
      await pumpEventQueue();
      expect(tokens.registered.last, ('fcm-token-2', 'android'));
    });

    test('switch off → release, no foreground banner; on → register',
        () async {
      final c = start();
      await pumpEventQueue();
      final controller = c.read(pushControllerProvider.notifier);

      expect(await controller.setEnabled(false), isTrue);
      await pumpEventQueue();
      expect(c.read(pushEnabledProvider), isFalse);
      expect(tokens.released, ['fcm-token-1']);
      messaging.foreground.add(PushMessage(title: '새 글'));
      messaging.tokenRefresh.add('fcm-token-2');
      await pumpEventQueue();
      expect(messaging.shown, isEmpty);
      expect(inbox.entries, isEmpty);
      expect(tokens.registered.length, 1);

      expect(await controller.setEnabled(true), isTrue);
      await pumpEventQueue();
      expect(tokens.registered.last, ('fcm-token-2', 'android'));
    });

    test('switch on refused (permission denied) → stays off', () async {
      final c = start();
      await pumpEventQueue();
      final controller = c.read(pushControllerProvider.notifier);
      await controller.setEnabled(false);
      messaging.permission = false;
      expect(await controller.setEnabled(true), isFalse);
      expect(c.read(pushEnabledProvider), isFalse);
    });

    test('foreground message → local notification + 알림함 entry', () async {
      final c = start();
      await pumpEventQueue();
      messaging.foreground.add(
        PushMessage(
          id: 'm1',
          title: '홍보',
          body: '새 소식',
          data: {'target_type': 'PROMOTION', 'target_id': '2'},
        ),
      );
      messaging.foreground.add(PushMessage(data: {'x': '1'}));
      await pumpEventQueue();
      expect(messaging.shown.single.data['target_id'], '2');
      final entry = inbox.entries.single;
      expect(entry.id, 'm1');
      expect(entry.targetType, 'PROMOTION');
      expect(entry.targetId, 2);
      expect(entry.read, isFalse);
      expect(c.read(pushInboxHasUnseenProvider), isTrue);
    });

    test('notification tap → navigates, stored + marked read', () async {
      final c = start();
      await pumpEventQueue();
      final routes = <String>[];
      c.read(pushControllerProvider.notifier)
        ..navigate = routes.add
        ..takePendingRoute();

      messaging.opened.add(
        PushMessage(
          id: 'm2',
          title: '새 글',
          body: '본문',
          data: {'target_type': 'FEED', 'target_id': '15'},
        ),
      );
      await pumpEventQueue();
      expect(routes, ['/feed/detail/15']);
      expect(inbox.entries.single.id, 'm2');
      expect(inbox.entries.single.read, isTrue);
      expect(c.read(pushInboxProvider).single.read, isTrue);
    });

    test('logout clears the 알림함', () async {
      final c = start();
      c.listen(pushInboxProvider, (_, _) {});
      await pumpEventQueue();
      await c.read(pushInboxProvider.notifier).add(
            PushMessage(id: 'm3', title: 't', data: {}).toInboxEntry(),
          );
      expect(inbox.entries, hasLength(1));
      c.read(_user.notifier).state = null;
      await pumpEventQueue();
      expect(inbox.entries, isEmpty);
      expect(c.read(pushInboxProvider), isEmpty);
    });

    test('Firebase unavailable → no-op, app keeps working', () async {
      final c = start(fake: _FakeMessaging(available: false));
      await pumpEventQueue();
      expect(c.read(pushControllerProvider), isFalse);
      expect(messaging.permissionRequests, 0);
      expect(tokens.registered, isEmpty);
      expect(
        await c.read(pushControllerProvider.notifier).setEnabled(false),
        isTrue,
      );
      expect(tokens.released, isEmpty);
    });

    test('taps: FEED / PROMOTION navigate, invalid ignored', () async {
      final c = start();
      await pumpEventQueue();
      final routes = <String>[];
      final controller = c.read(pushControllerProvider.notifier)
        ..navigate = routes.add;
      expect(controller.takePendingRoute(), isNull);

      for (final data in <Map<String, dynamic>>[
        {'target_type': 'FEED', 'target_id': '15'},
        {'target_type': 'PROMOTION', 'target_id': 2},
        {'target_type': 'PROMOTION', 'target_id': '0'},
        {'foo': 'bar'},
      ]) {
        messaging.opened.add(PushMessage(data: data));
      }
      await pumpEventQueue();
      expect(routes, ['/feed/detail/15', '/feed/detail/-2']);
    });

    test('launch from notification → pending until splash routes', () async {
      final c = start(
        fake: _FakeMessaging(
          initial: PushMessage(
            data: {'target_type': 'PROMOTION', 'target_id': '2'},
          ),
        ),
      );
      await pumpEventQueue();
      final routes = <String>[];
      final controller = c.read(pushControllerProvider.notifier)
        ..navigate = routes.add;
      expect(routes, isEmpty);
      expect(controller.takePendingRoute(), '/feed/detail/-2');
      expect(controller.takePendingRoute(), isNull);
    });
  });

  testWidgets('promotion push tap on ended promotion → 종료 안내, no /feeds',
      (tester) async {
    late _FakeAdapter adapter;
    await tester.runAsync(() async {
      final (api, a) = await _client((_) => (404, {'detail': 'Not Found'}));
      adapter = a;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(DioFeedRepository(api)),
          ],
          child: const MaterialApp(home: FeedDetailPage(feedId: '-2')),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(adapter.requests.map((r) => r.path), ['/promotions/2']);
    expect(find.text(promotionEndedMessage), findsOneWidget);
  });
}
