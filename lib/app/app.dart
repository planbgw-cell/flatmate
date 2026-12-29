import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/push/push_controller.dart';
import '../core/push/push_inbox.dart';
import '../core/push/push_target.dart';
import '../features/auth/presentation/providers/auth_provider.dart';
import 'routes/app_router.dart';
import 'theme/app_theme.dart';

class FlatmateApp extends ConsumerStatefulWidget {
  const FlatmateApp({super.key, this.router});

  /// Overrides the default router (tests).
  final GoRouter? router;

  @override
  ConsumerState<FlatmateApp> createState() => _FlatmateAppState();
}

class _FlatmateAppState extends ConsumerState<FlatmateApp>
    with WidgetsBindingObserver {
  late final GoRouter _router = widget.router ?? createAppRouter();

  @override
  void initState() {
    super.initState();
    // Registered before the Router's own observer, so App Links are handled
    // here first (see didPushRouteInformation).
    WidgetsBinding.instance.addObserver(this);
    final link = launchAppLink();
    if (link != null) ref.read(pushControllerProvider.notifier).openLink(link);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// App Link while running: opened on top of the current screen. Returning
  /// true keeps go_router from replacing the stack with the raw URL.
  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    final uri = routeInformation.uri;
    if (!PushTarget.isAppLink(uri)) return false;
    ref.read(pushControllerProvider.notifier).openLink(uri);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // App-wide session: restores the user (→ 대표 동네 binding) on start and
    // mirrors dong changes to the server.
    ref.listen(authProvider, (_, _) {});
    ref.listen(primaryLocationSyncProvider, (_, _) {});
    // FCM token sync + notification taps (no-op when Firebase is unavailable).
    ref.listen(pushControllerProvider, (_, _) {});
    // Kept alive so logout clears the 알림함 even when the bell isn't shown.
    ref.listen(pushInboxProvider, (_, _) {});
    ref.read(pushControllerProvider.notifier).navigate = _router.push;

    return MaterialApp.router(
      title: 'Flatmate',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      routerConfig: _router,
    );
  }
}
