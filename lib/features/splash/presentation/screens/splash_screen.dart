import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/config/app_config.dart';
import '../../../../app/routes/app_router.dart';
import '../../../../app/routes/route_names.dart';
import '../../../../core/auth/token_storage.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/push/push_controller.dart';
import '../../../../core/update/app_update.dart';
import '../../../../core/update/update_dialog.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

/// Brand splash — warm-up then enter main feed shell.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.92, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();
    _bootstrap();
  }

  /// GPS permission is requested only when the user asks for "내 위치".
  /// Waits for the session restore so the feed opens on the 대표 동네.
  Future<void> _bootstrap() async {
    final container = ProviderScope.containerOf(context, listen: false);
    // Fail-open: a slow or failed version check must not block entry.
    final updateFuture = AppUpdateChecker()
        .check()
        .timeout(AppUpdateChecker.timeout, onTimeout: () => null);
    await Future.wait([
      Future<void>.delayed(const Duration(milliseconds: 1700)),
      container
          .read(authProvider.future)
          .timeout(const Duration(seconds: 5))
          .then<void>((_) {}, onError: (Object _) {}),
      updateFuture.then<void>((_) {}, onError: (Object _) {}),
    ]);
    if (!mounted) return;
    final signedIn = sl<TokenStorage>().hasSession;
    // Real API: first launch starts at login (sign-up → JWT); mock stays open.
    final mustLogin = !signedIn && !sl<AppConfig>().useMockApi;
    context.go(mustLogin ? RouteNames.login : RouteNames.home);
    // App launched from a notification: open its detail on top (detail
    // routes are public, so this works before login too).
    final pushRoute =
        container.read(pushControllerProvider.notifier).takePendingRoute();
    if (pushRoute != null) context.push(pushRoute);
    final prompt = await updateFuture;
    final dialogContext = rootNavigatorKey.currentContext;
    if (prompt == null || dialogContext == null || !dialogContext.mounted) {
      return;
    }
    await showUpdateDialog(dialogContext, prompt);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: FadeTransition(
        opacity: _fade,
        child: ScaleTransition(
          scale: _scale,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/icon/splash_logo.png',
                  width: 180,
                  height: 180,
                  filterQuality: FilterQuality.high,
                ),
                const SizedBox(height: 16),
                Text(
                  '우리 동네 자취·알바·생활정보',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 40),
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
