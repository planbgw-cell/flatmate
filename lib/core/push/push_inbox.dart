import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import 'push_target.dart';

/// One received push in the in-app 알림함 (device-local).
@immutable
class PushInboxEntry {
  const PushInboxEntry({
    required this.id,
    this.title,
    this.body,
    this.targetType,
    this.targetId,
    this.roomId,
    required this.receivedAt,
    this.read = false,
    this.seen = false,
  });

  /// FCM payload (`target_type`, `target_id`, `room_id`) → entry.
  factory PushInboxEntry.fromData({
    required String id,
    String? title,
    String? body,
    required Map<String, dynamic> data,
    required DateTime receivedAt,
  }) {
    final type = data['target_type']?.toString().trim().toUpperCase();
    final room = data['room_id']?.toString().trim();
    return PushInboxEntry(
      id: id,
      title: title,
      body: body,
      targetType: type == null || type.isEmpty ? null : type,
      targetId: int.tryParse(data['target_id']?.toString().trim() ?? ''),
      roomId: room == null || room.isEmpty ? null : room,
      receivedAt: receivedAt,
    );
  }

  factory PushInboxEntry.fromJson(Map<String, dynamic> json) => PushInboxEntry(
        id: json['id'].toString(),
        title: json['title'] as String?,
        body: json['body'] as String?,
        targetType: json['target_type'] as String?,
        targetId: (json['target_id'] as num?)?.toInt(),
        roomId: json['room_id'] as String?,
        receivedAt: DateTime.parse(json['received_at'] as String),
        read: json['read'] == true,
        seen: json['seen'] == true,
      );

  final String id;
  final String? title;
  final String? body;

  /// `FEED` / `PROMOTION` / `CHAT` / `NOTICE`.
  final String? targetType;
  final int? targetId;
  final String? roomId;
  final DateTime receivedAt;

  /// Tapped (opened its target).
  final bool read;

  /// Listed while the 알림함 was opened (drives the bell dot).
  final bool seen;

  /// Same shape as the FCM `data`, for `PushController.handleOpen`.
  Map<String, dynamic> get data => {
        'target_type': ?targetType,
        'target_id': ?targetId?.toString(),
        'room_id': ?roomId,
      };

  PushTarget? get target => PushTarget.parse(data);

  PushInboxEntry copyWith({bool? read, bool? seen}) => PushInboxEntry(
        id: id,
        title: title,
        body: body,
        targetType: targetType,
        targetId: targetId,
        roomId: roomId,
        receivedAt: receivedAt,
        read: read ?? this.read,
        seen: seen ?? this.seen,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'target_type': targetType,
        'target_id': targetId,
        'room_id': roomId,
        'received_at': receivedAt.toIso8601String(),
        'read': read,
        'seen': seen,
      };
}

/// Newest first, unique by id (an existing entry keeps its read/seen state),
/// at most [maxEntries].
List<PushInboxEntry> mergeInbox(
  List<PushInboxEntry> entries,
  PushInboxEntry entry, {
  int maxEntries = PushInboxStore.maxEntries,
}) {
  final merged = entries.any((e) => e.id == entry.id)
      ? entries
      : [entry, ...entries];
  return sortInbox(merged).take(maxEntries).toList();
}

List<PushInboxEntry> sortInbox(Iterable<PushInboxEntry> entries) =>
    entries.toList()..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));

abstract class PushInboxStore {
  static const maxEntries = 100;

  Future<List<PushInboxEntry>> load();

  Future<void> save(List<PushInboxEntry> entries);

  Future<List<PushInboxEntry>> add(PushInboxEntry entry) async {
    final entries = mergeInbox(await load(), entry);
    await save(entries);
    return entries;
  }
}

/// [SharedPreferencesAsync] has no cache, so entries written by the FCM
/// background isolate are visible to the app isolate on the next [load].
class PrefsPushInboxStore extends PushInboxStore {
  static const prefsKey = 'push_inbox_v1';

  @override
  Future<List<PushInboxEntry>> load() async {
    try {
      final raw = await SharedPreferencesAsync().getString(prefsKey);
      if (raw == null) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <PushInboxEntry>[];
      for (final item in decoded) {
        try {
          entries.add(
            PushInboxEntry.fromJson(Map<String, dynamic>.from(item as Map)),
          );
        } catch (_) {}
      }
      return entries;
    } catch (e) {
      debugPrint('Push inbox load failed: $e');
      return const [];
    }
  }

  @override
  Future<void> save(List<PushInboxEntry> entries) async {
    try {
      final prefs = SharedPreferencesAsync();
      if (entries.isEmpty) {
        await prefs.remove(prefsKey);
      } else {
        await prefs.setString(
          prefsKey,
          jsonEncode([for (final e in entries) e.toJson()]),
        );
      }
    } catch (e) {
      debugPrint('Push inbox save failed: $e');
    }
  }
}

final pushInboxStoreProvider = Provider<PushInboxStore>((ref) {
  return PrefsPushInboxStore();
});

/// 알림함 entries; cleared on logout.
class PushInboxNotifier extends Notifier<List<PushInboxEntry>> {
  PushInboxStore get _store => ref.read(pushInboxStoreProvider);

  @override
  List<PushInboxEntry> build() {
    ref.listen(currentUserIdProvider, (previous, next) {
      if (previous != null && next == null) clear();
    });
    Future.microtask(reload);
    return const [];
  }

  Future<void> _queue = Future.value();

  /// Store read-modify-writes run one at a time so a slow [reload] can't
  /// overwrite a newer [add].
  Future<void> _serial(Future<void> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> reload() => _serial(() async {
        state = sortInbox(await _store.load());
      });

  Future<void> add(PushInboxEntry entry) => _serial(() async {
        state = await _store.add(entry);
      });

  Future<void> markRead(String id) => _update(
        (e) => e.id == id && !e.read ? e.copyWith(read: true, seen: true) : e,
      );

  Future<void> markAllSeen() =>
      _update((e) => e.seen ? e : e.copyWith(seen: true));

  Future<void> clear() => _serial(() async {
        state = const [];
        await _store.save(const []);
      });

  Future<void> _update(PushInboxEntry Function(PushInboxEntry) change) =>
      _serial(() async {
        final entries = sortInbox((await _store.load()).map(change));
        state = entries;
        await _store.save(entries);
      });
}

final pushInboxProvider =
    NotifierProvider<PushInboxNotifier, List<PushInboxEntry>>(
  PushInboxNotifier.new,
);

/// Bell dot: something arrived since the 알림함 was last opened.
final pushInboxHasUnseenProvider = Provider<bool>((ref) {
  return ref.watch(pushInboxProvider).any((e) => !e.seen);
});
