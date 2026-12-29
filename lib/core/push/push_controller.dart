import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../di/injection.dart';
import '../network/api_client.dart';
import 'push_inbox.dart';
import 'push_messaging.dart';
import 'push_target.dart';
import 'push_token_repository.dart';

final pushMessagingProvider = Provider<PushMessaging>((ref) {
  return FirebasePushMessaging();
});

final pushTokenRepositoryProvider = Provider<PushTokenRepository>((ref) {
  return PushTokenRepository(sl<ApiClient>());
});

/// 마이플랫 [푸시 알림] switch, persisted on the device (default on).
class PushEnabledNotifier extends Notifier<bool> {
  static const prefsKey = 'push_enabled';

  SharedPreferences? get _prefs => sl.isRegistered<SharedPreferences>()
      ? sl<SharedPreferences>()
      : null;

  @override
  bool build() => _prefs?.getBool(prefsKey) ?? true;

  Future<void> set(bool enabled) async {
    state = enabled;
    await _prefs?.setBool(prefsKey, enabled);
  }
}

final pushEnabledProvider =
    NotifierProvider<PushEnabledNotifier, bool>(PushEnabledNotifier.new);

/// FCM token ↔ server (`/devices/push-token`) and notification taps.
///
/// State: whether push is available (Firebase initialized). Every failure is
/// swallowed so feeds / chat / 관심목록 work without push.
class PushController extends Notifier<bool> {
  PushMessaging get _messaging => ref.read(pushMessagingProvider);

  final _subscriptions = <StreamSubscription<Object?>>[];
  String? _token;

  /// User the current token is linked to on the server.
  String? _linkedUserId;
  bool _routerReady = false;
  String? _pendingRoute;

  /// Set by the app root (`GoRouter.push`).
  void Function(String route)? navigate;

  @override
  bool build() {
    ref.listen(currentUserIdProvider, (_, _) => _sync());
    ref.listen(pushEnabledProvider, (_, _) => _sync());
    ref.onDispose(() {
      for (final s in _subscriptions) {
        s.cancel();
      }
    });
    Future.microtask(_start);
    return false;
  }

  Future<void> _start() async {
    if (!await _messaging.init()) return;
    state = true;
    _subscriptions
      ..add(_messaging.onOpened.listen(openMessage))
      ..add(_messaging.onForegroundMessage.listen(_onForeground))
      ..add(_messaging.onTokenRefresh.listen(_onTokenRefresh));
    final initial = await _messaging.initialOpenMessage();
    if (initial != null) openMessage(initial);
    if (ref.read(pushEnabledProvider)) await _messaging.requestPermission();
    _token = await _messaging.getToken();
    await _sync();
  }

  void _onTokenRefresh(String token) {
    _token = token;
    _linkedUserId = null;
    _sync();
  }

  void _onForeground(PushMessage message) {
    if (!ref.read(pushEnabledProvider)) return;
    if ((message.title ?? message.body) == null) return;
    unawaited(ref.read(pushInboxProvider.notifier).add(message.toInboxEntry()));
    _messaging.showLocal(message);
  }

  /// Registers for a signed-in user with the switch on; otherwise releases a
  /// previously linked token (logout / 알림 끄기) without blocking the caller.
  Future<void> _sync() async {
    final token = _token;
    if (!state || token == null) return;
    final userId = ref.read(currentUserIdProvider);
    final wanted = userId != null && ref.read(pushEnabledProvider);
    final repo = ref.read(pushTokenRepositoryProvider);
    if (wanted) {
      if (_linkedUserId == userId) return;
      _linkedUserId = userId;
      try {
        await repo.register(token, platform: _messaging.platform);
      } catch (e) {
        _linkedUserId = null;
        debugPrint('Push token register failed: $e');
      }
    } else if (_linkedUserId != null) {
      _linkedUserId = null;
      unawaited(
        repo.release(token).catchError((Object e) {
          debugPrint('Push token release failed: $e');
        }),
      );
    }
  }

  /// [푸시 알림] switch. `false` when turning on was refused (no permission).
  Future<bool> setEnabled(bool enabled) async {
    if (enabled && state && !await _messaging.requestPermission()) {
      return false;
    }
    await ref.read(pushEnabledProvider.notifier).set(enabled);
    if (enabled && state && _token == null) {
      _token = await _messaging.getToken();
      await _sync();
    }
    return true;
  }

  /// System / local notification tap: opens the target and records the
  /// message in the 알림함 as read (it may not be stored yet, e.g. iOS).
  void openMessage(PushMessage message) {
    handleOpen(message.data);
    final inbox = ref.read(pushInboxProvider.notifier);
    unawaited(() async {
      if (message.title != null || message.body != null) {
        await inbox.add(message.toInboxEntry());
      }
      await inbox.markRead(message.id);
    }());
  }

  /// Single router entry for push targets (notification taps, 알림함 rows).
  void handleOpen(Map<String, dynamic> data) {
    final route = PushTarget.parse(data)?.route;
    if (route == null) return;
    final go = navigate;
    if (!_routerReady || go == null) {
      _pendingRoute = route;
      return;
    }
    go(route);
  }

  /// App Link (`https://flatmate.kr/...`); unknown links are ignored.
  void openLink(Uri uri) {
    final target = PushTarget.fromUri(uri);
    if (target != null) handleOpen(target.data);
  }

  /// Called once the splash has routed; returns a launch-tap route to open.
  String? takePendingRoute() {
    _routerReady = true;
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }
}

final pushControllerProvider =
    NotifierProvider<PushController, bool>(PushController.new);
