import 'dart:async';

import 'package:flatmate_app/core/push/push_controller.dart';
import 'package:flatmate_app/core/push/push_inbox.dart';
import 'package:flatmate_app/core/push/push_messaging.dart';
import 'package:flatmate_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:flatmate_app/features/notice/domain/notice.dart';
import 'package:flatmate_app/features/notice/domain/notice_repository.dart';
import 'package:flatmate_app/features/notice/presentation/providers/notice_provider.dart';
import 'package:flatmate_app/features/notice/presentation/screens/notice_by_id_page.dart';
import 'package:flatmate_app/features/notifications/presentation/notification_inbox_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_push_inbox_store.dart';

/// Firebase unavailable (as on the test host).
class _NoPush implements PushMessaging {
  @override
  Future<bool> init() async => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> getToken() async => null;
  @override
  String get platform => 'android';
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();
  @override
  Stream<PushMessage> get onForegroundMessage => const Stream.empty();
  @override
  Stream<PushMessage> get onOpened => const Stream.empty();
  @override
  Future<PushMessage?> initialOpenMessage() async => null;
  @override
  Future<void> showLocal(PushMessage message) async {}
}

class _Notices implements NoticeRepository {
  @override
  Future<List<Notice>> getNotices({int limit = 50}) async => [
        Notice(
          id: 3,
          title: '서비스 점검 안내',
          content: '12월 28일 02:00~04:00 점검',
          isPinned: false,
          createdAt: DateTime(2026, 12, 20),
          updatedAt: DateTime(2026, 12, 20),
        ),
      ];
}

PushInboxEntry _entry(
  String id, {
  String? type,
  int? targetId,
  String? roomId,
  int minutesAgo = 0,
  bool read = false,
  bool seen = false,
}) =>
    PushInboxEntry(
      id: id,
      title: '알림 $id',
      body: '본문 $id',
      targetType: type,
      targetId: targetId,
      roomId: roomId,
      receivedAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
      read: read,
      seen: seen,
    );

void main() {
  group('저장 규칙', () {
    test('newest first, unique id keeps read state, max 100', () {
      final old = _entry('a', minutesAgo: 10, read: true);
      var list = mergeInbox(const [], old);
      list = mergeInbox(list, _entry('b', minutesAgo: 1));
      list = mergeInbox(list, _entry('a'));
      expect(list.map((e) => e.id), ['b', 'a']);
      expect(list.last.read, isTrue);

      for (var i = 0; i < 120; i++) {
        list = mergeInbox(list, _entry('n$i', minutesAgo: -i));
      }
      expect(list, hasLength(PushInboxStore.maxEntries));
      expect(list.first.id, 'n119');
    });

    test('entry json round trip + handleOpen data', () {
      final entry = PushInboxEntry.fromData(
        id: 'm1',
        title: '채팅',
        body: '안녕하세요',
        data: {'target_type': 'chat', 'target_id': '5', 'room_id': 'r1'},
        receivedAt: DateTime.utc(2026, 12, 27, 10),
      );
      final restored = PushInboxEntry.fromJson(entry.toJson());
      expect(restored.targetType, 'CHAT');
      expect(restored.targetId, 5);
      expect(restored.roomId, 'r1');
      expect(restored.receivedAt, entry.receivedAt);
      expect(restored.data, {
        'target_type': 'CHAT',
        'target_id': '5',
        'room_id': 'r1',
      });
      expect(restored.target?.route, '/chat/room/r1');
    });

    test('markRead / markAllSeen / clear', () async {
      final store = MemoryPushInboxStore([_entry('a'), _entry('b')]);
      final c = ProviderContainer(
        overrides: [
          pushInboxStoreProvider.overrideWithValue(store),
          currentUserIdProvider.overrideWithValue('7'),
        ],
      );
      addTearDown(c.dispose);
      final inbox = c.read(pushInboxProvider.notifier);
      await pumpEventQueue();
      expect(c.read(pushInboxHasUnseenProvider), isTrue);

      await inbox.markRead('a');
      expect(store.entries.firstWhere((e) => e.id == 'a').read, isTrue);
      expect(store.entries.firstWhere((e) => e.id == 'b').read, isFalse);
      expect(c.read(pushInboxHasUnseenProvider), isTrue);

      await inbox.markAllSeen();
      expect(c.read(pushInboxHasUnseenProvider), isFalse);
      expect(store.entries.firstWhere((e) => e.id == 'b').read, isFalse);

      await inbox.clear();
      expect(store.entries, isEmpty);
      expect(c.read(pushInboxProvider), isEmpty);
    });
  });

  group('알림함 화면', () {
    late MemoryPushInboxStore store;
    late ProviderContainer container;
    late List<String> routes;

    Future<void> pumpInbox(
      WidgetTester tester,
      List<PushInboxEntry> entries,
    ) async {
      store = MemoryPushInboxStore(entries);
      routes = [];
      container = ProviderContainer(
        overrides: [
          pushInboxStoreProvider.overrideWithValue(store),
          pushMessagingProvider.overrideWithValue(_NoPush()),
          currentUserIdProvider.overrideWithValue('7'),
        ],
      );
      addTearDown(container.dispose);
      container.read(pushControllerProvider.notifier)
        ..navigate = routes.add
        ..takePendingRoute();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: NotificationInboxScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('empty → 아직 받은 알림이 없어요.', (tester) async {
      await pumpInbox(tester, const []);
      expect(find.byKey(const ValueKey('inbox-empty')), findsOneWidget);
      expect(find.text(NotificationInboxScreen.emptyMessage), findsOneWidget);
      expect(container.read(pushInboxHasUnseenProvider), isFalse);
    });

    testWidgets('list: newest first, unread dot, entering clears the bell',
        (tester) async {
      await pumpInbox(tester, [
        _entry('old', type: 'FEED', targetId: 15, minutesAgo: 90, read: true),
        _entry('new', type: 'PROMOTION', targetId: 2, minutesAgo: 5),
      ]);

      final titles = tester
          .widgetList<Text>(find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('inbox-title-'),
          ))
          .map((t) => t.data)
          .toList();
      expect(titles, ['알림 new', '알림 old']);
      expect(find.text('본문 new'), findsOneWidget);
      expect(find.text('5분 전'), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox-unread-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox-unread-old')), findsNothing);

      expect(container.read(pushInboxHasUnseenProvider), isFalse);
      expect(store.entries.every((e) => e.seen), isTrue);
      expect(store.entries.firstWhere((e) => e.id == 'new').read, isFalse);
    });

    testWidgets('tap → read + FEED / PROMOTION / CHAT / NOTICE routes',
        (tester) async {
      await pumpInbox(tester, [
        _entry('f', type: 'FEED', targetId: 15, minutesAgo: 1),
        _entry('p', type: 'PROMOTION', targetId: 2, minutesAgo: 2),
        _entry('c', type: 'CHAT', roomId: 'r1', minutesAgo: 3),
        _entry('n', type: 'NOTICE', targetId: 3, minutesAgo: 4),
      ]);

      for (final id in ['f', 'p', 'c', 'n']) {
        await tester.tap(find.byKey(ValueKey('inbox-item-$id')));
        await tester.pumpAndSettle();
      }
      expect(routes, [
        '/feed/detail/15',
        '/feed/detail/-2',
        '/chat/room/r1',
        '/notice/3',
      ]);
      expect(store.entries.every((e) => e.read), isTrue);
      expect(find.byKey(const ValueKey('inbox-unread-f')), findsNothing);
    });

    testWidgets('unroutable entry → read, snackbar, no navigation',
        (tester) async {
      await pumpInbox(tester, [_entry('x', type: 'ETC', targetId: 1)]);
      await tester.tap(find.byKey(const ValueKey('inbox-item-x')));
      await tester.pumpAndSettle();
      expect(routes, isEmpty);
      expect(find.text('이동할 수 없는 알림이에요.'), findsOneWidget);
      expect(store.entries.single.read, isTrue);
    });
  });

  group('NoticeByIdPage', () {
    Future<void> pumpNotice(WidgetTester tester, int id) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [noticeRepositoryProvider.overrideWithValue(_Notices())],
          child: MaterialApp(home: NoticeByIdPage(noticeId: id)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('found → notice detail', (tester) async {
      await pumpNotice(tester, 3);
      expect(find.text('서비스 점검 안내'), findsOneWidget);
      expect(find.text('12월 28일 02:00~04:00 점검'), findsOneWidget);
    });

    testWidgets('missing → 안내 + 공지사항 목록 버튼', (tester) async {
      await pumpNotice(tester, 99);
      expect(find.text(NoticeByIdPage.missingMessage), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-by-id-list')), findsOneWidget);
    });
  });
}
