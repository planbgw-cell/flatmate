import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_inbox.dart';
import 'push_target.dart';

/// Received or tapped FCM message.
class PushMessage {
  PushMessage({
    String? id,
    this.title,
    this.body,
    this.data = const {},
    DateTime? sentAt,
  })  : id = id ?? 'local-${DateTime.now().microsecondsSinceEpoch}',
        sentAt = sentAt ?? DateTime.now();

  factory PushMessage.fromRemote(RemoteMessage m) => PushMessage(
        id: m.messageId,
        title: m.notification?.title,
        body: m.notification?.body,
        data: m.data,
        sentAt: m.sentTime,
      );

  /// FCM `messageId`; keys the 알림함 entry.
  final String id;
  final String? title;
  final String? body;
  final Map<String, dynamic> data;
  final DateTime sentAt;

  PushInboxEntry toInboxEntry() => PushInboxEntry.fromData(
        id: id,
        title: title,
        body: body,
        data: data,
        receivedAt: sentAt,
      );
}

/// Local notification payload key carrying [PushMessage.id].
const _messageIdKey = '_mid';

/// Messages received while the app is in the background / terminated
/// (separate isolate): only recorded in the 알림함.
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {
  DartPluginRegistrant.ensureInitialized();
  await PrefsPushInboxStore().add(
    PushMessage.fromRemote(message).toInboxEntry(),
  );
}

/// FCM + local notifications seam; tests swap in a fake.
abstract class PushMessaging {
  /// `false` when Firebase is unavailable (no config, unsupported platform);
  /// push then stays off and the app works as before.
  Future<bool> init();

  Future<bool> requestPermission();

  Future<String?> getToken();

  /// `android` / `ios` (`PushTokenIn.platform`).
  String get platform;

  Stream<String> get onTokenRefresh;

  Stream<PushMessage> get onForegroundMessage;

  /// Notification taps while the app is alive: FCM (background) and local
  /// (foreground) notifications.
  Stream<PushMessage> get onOpened;

  /// Notification that launched the app, if any.
  Future<PushMessage?> initialOpenMessage();

  Future<void> showLocal(PushMessage message);
}

class FirebasePushMessaging implements PushMessaging {
  static const channelId = 'flatmate_default';
  static const _channelName = '플랫메이트 알림';

  final _local = FlutterLocalNotificationsPlugin();
  final _tokenRefresh = StreamController<String>.broadcast();
  final _foreground = StreamController<PushMessage>.broadcast();
  final _opened = StreamController<PushMessage>.broadcast();
  bool _ready = false;

  @override
  String get platform => Platform.isIOS ? 'ios' : 'android';

  @override
  Stream<String> get onTokenRefresh => _tokenRefresh.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => _foreground.stream;

  @override
  Stream<PushMessage> get onOpened => _opened.stream;

  @override
  Future<bool> init() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) {
          final message = _fromPayload(response.payload);
          if (message != null) _opened.add(message);
        },
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              channelId,
              _channelName,
              importance: Importance.high,
            ),
          );
      // The server sends by FCM registration token (`fcm_token`); the FID
      // register()/onRegistered API would disable tokens.
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.onTokenRefresh.listen(_tokenRefresh.add);
      FirebaseMessaging.onMessage.listen(
        (m) => _foreground.add(PushMessage.fromRemote(m)),
      );
      FirebaseMessaging.onMessageOpenedApp.listen(
        (m) => _opened.add(PushMessage.fromRemote(m)),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Push disabled: $e');
      _ready = false;
    }
    return _ready;
  }

  static PushMessage? _fromPayload(String? payload) {
    final data = PushTarget.decodePayload(payload);
    if (data == null) return null;
    final id = data.remove(_messageIdKey)?.toString();
    return PushMessage(id: id, data: data);
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> getToken() async {
    if (!_ready) return null;
    try {
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PushMessage?> initialOpenMessage() async {
    if (!_ready) return null;
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) return PushMessage.fromRemote(initial);
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        return _fromPayload(launch!.notificationResponse?.payload);
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<void> showLocal(PushMessage message) async {
    if (!_ready) return;
    try {
      await _local.show(
        id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
        title: message.title,
        body: message.body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            _channelName,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        payload: PushTarget.encodePayload({
          ...message.data,
          _messageIdKey: message.id,
        }),
      );
    } catch (e) {
      debugPrint('Local notification failed: $e');
    }
  }
}
