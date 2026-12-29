import 'dart:convert';

enum PushTargetType { feed, promotion, chat, notice }

/// Notification tap target from FCM `data` (`target_type`, `target_id`,
/// `room_id`).
class PushTarget {
  const PushTarget(this.type, this.id, {this.roomId});

  final PushTargetType type;

  /// Server id; always positive (a promotion's own id, not the feed `-id`).
  /// 0 for a chat addressed only by [roomId].
  final int id;

  /// Chat room (CHAT only).
  final String? roomId;

  /// `null` unless the type is known and its target is present:
  /// FEED / PROMOTION / NOTICE need `target_id` > 0, CHAT needs `room_id`
  /// (or a positive `target_id` used as the room id).
  static PushTarget? parse(Map<String, dynamic> data) {
    final type = switch (data['target_type']?.toString().trim().toUpperCase()) {
      'FEED' => PushTargetType.feed,
      'PROMOTION' => PushTargetType.promotion,
      'CHAT' => PushTargetType.chat,
      'NOTICE' => PushTargetType.notice,
      _ => null,
    };
    if (type == null) return null;
    final id = int.tryParse(data['target_id']?.toString().trim() ?? '');
    final positiveId = id != null && id > 0 ? id : null;
    if (type == PushTargetType.chat) {
      final room = data['room_id']?.toString().trim();
      final roomId = room != null && room.isNotEmpty
          ? room
          : positiveId?.toString();
      if (roomId == null) return null;
      return PushTarget(type, positiveId ?? 0, roomId: roomId);
    }
    if (positiveId == null) return null;
    return PushTarget(type, positiveId);
  }

  static const appLinkHost = 'flatmate.kr';
  static final _digits = RegExp(r'^\d+$');

  /// Android App Link of the public site (AndroidManifest intent filter).
  static bool isAppLink(Uri uri) =>
      uri.scheme == 'https' && uri.host == appLinkHost;

  /// `/feed/{id}`, `/feeds/{id}` → FEED, `/promo/{id}` → PROMOTION; `null`
  /// for any other link.
  static PushTarget? fromUri(Uri uri) {
    if (!isAppLink(uri)) return null;
    final segments = [
      for (final s in uri.pathSegments)
        if (s.isNotEmpty) s,
    ];
    if (segments.length != 2 || !_digits.hasMatch(segments[1])) return null;
    final type = switch (segments[0]) {
      'feed' || 'feeds' => PushTargetType.feed,
      'promo' => PushTargetType.promotion,
      _ => null,
    };
    final id = int.tryParse(segments[1]);
    if (type == null || id == null || id <= 0) return null;
    return PushTarget(type, id);
  }

  /// Same shape as the FCM `data`, for `PushController.handleOpen`.
  Map<String, dynamic> get data => {
        'target_type': type.name.toUpperCase(),
        if (id > 0) 'target_id': '$id',
        'room_id': ?roomId,
      };

  /// Local notification payload (JSON of the FCM `data`).
  static PushTarget? parsePayload(String? payload) {
    final data = decodePayload(payload);
    return data == null ? null : parse(data);
  }

  static String encodePayload(Map<String, dynamic> data) => jsonEncode(data);

  static Map<String, dynamic>? decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  /// Promotions use the feed list's negative id so the detail loads
  /// `GET /promotions/{id}` (never `/feeds/-id`).
  String get route => switch (type) {
        PushTargetType.feed => '/feed/detail/$id',
        PushTargetType.promotion => '/feed/detail/-$id',
        PushTargetType.chat => '/chat/room/$roomId',
        PushTargetType.notice => '/notice/$id',
      };

  @override
  bool operator ==(Object other) =>
      other is PushTarget &&
      other.type == type &&
      other.id == id &&
      other.roomId == roomId;

  @override
  int get hashCode => Object.hash(type, id, roomId);
}
