import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../feed/domain/models/feed_item.dart';
import '../../../feed/presentation/feed_actions.dart';
import '../../../feed/presentation/providers/feed_provider.dart';
import '../providers/my_feeds_provider.dart';
import '../widgets/my_feed_tile.dart';

/// Bottom-tab [관심목록] — liked feeds (`GET /users/me/likes`).
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('관심목록')),
      body: user == null
          ? Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                children: [
                  const SizedBox(height: 48),
                  Text(
                    '로그인하면 관심 표시한 글을 모아볼 수 있어요.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    label: '로그인 / 회원가입',
                    onPressed: () => context.push(RouteNames.login),
                  ),
                ],
              ),
            )
          : const _LikesBody(),
    );
  }
}

class _LikesBody extends ConsumerStatefulWidget {
  const _LikesBody();

  @override
  ConsumerState<_LikesBody> createState() => _LikesBodyState();
}

class _LikesBodyState extends ConsumerState<_LikesBody> {
  bool _opening = false;

  void _open(FeedItem item) {
    if (item.isPromotion) {
      _openPromotion(item);
    } else {
      context.push(RouteNames.feedDetail, extra: item);
    }
  }

  /// Re-checks `GET /promotions/{id}`: paused / expired ones get a notice
  /// with an unlike option instead of a stale detail.
  Future<void> _openPromotion(FeedItem item) async {
    if (_opening) return;
    _opening = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final fresh = await ref.read(feedRepositoryProvider).fetchById(item.id);
      if (!mounted) return;
      if (fresh == null) {
        await _showEnded(item);
        return;
      }
      context.push(
        RouteNames.feedDetail,
        extra: fresh.copyWith(isFavorite: true, likeCount: item.likeCount),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : '홍보 정보를 불러오지 못했어요.',
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  Future<void> _showEnded(FeedItem item) async {
    final unlike = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('promo-ended-dialog'),
        content: const Text(promotionEndedMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('닫기'),
          ),
          TextButton(
            key: const ValueKey('promo-ended-unlike'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('관심 해제'),
          ),
        ],
      ),
    );
    if (unlike == true && mounted) await _unlike(item);
  }

  Future<void> _unlike(FeedItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(myLikesProvider.notifier).unlike(item);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e is ApiException ? e.message : '관심 해제에 실패했어요.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final likesAsync = ref.watch(myLikesProvider);
    final items = likesAsync.value;
    if (items == null) {
      return likesAsync.hasError
          ? Center(
              child: Text(
                likesAsync.error is ApiException
                    ? (likesAsync.error as ApiException).message
                    : '목록을 불러오지 못했어요.',
                style: AppTypography.bodyMedium,
              ),
            )
          : const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => ref.refresh(myLikesProvider.future),
      child: items.isEmpty
          ? ListView(
              key: const ValueKey('favorites-empty'),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 96),
                const Icon(
                  Icons.favorite_border_rounded,
                  size: 48,
                  color: AppColors.iconMuted,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  '홈에서 관심 있는 방이나 동네 소식을 담아보세요',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Center(
                  child: FilledButton(
                    key: const ValueKey('favorites-go-home'),
                    onPressed: () => context.go(RouteNames.home),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppSpacing.cardRadius),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.sm,
                      ),
                    ),
                    child: Text(
                      '홈으로',
                      style: AppTypography.titleMedium.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              itemCount: items.length,
              itemBuilder: (_, index) {
                final item = items[index];
                return MyFeedTile(
                  key: ValueKey('my-like-${item.id}'),
                  item: item,
                  asCard: true,
                  showClosedBadge: true,
                  onTap: () => _open(item),
                  trailing: IconButton(
                    key: ValueKey('my-like-heart-${item.id}'),
                    tooltip: '관심 해제',
                    icon: const Icon(
                      Icons.favorite_rounded,
                      color: AppColors.accent,
                    ),
                    onPressed: () => _unlike(item),
                  ),
                );
              },
            ),
    );
  }
}
