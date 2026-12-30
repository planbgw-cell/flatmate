import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/common_widgets/skeleton_card.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../feed/presentation/feed_actions.dart';
import '../../../feed/presentation/widgets/feed_card_item.dart';
import '../../../location/presentation/providers/location_provider.dart';
import '../providers/search_provider.dart';

/// `GET /feeds?q=` results as feed cards (infinite scroll).
class SearchResultWidget extends ConsumerWidget {
  const SearchResultWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resultsAsync = ref.watch(searchResultsProvider);
    final data = resultsAsync.value;
    if (data == null) {
      if (resultsAsync.hasError) {
        final error = resultsAsync.error;
        return Center(
          child: Text(
            error is ApiException ? error.message : '검색하지 못했어요.',
            style: AppTypography.bodyMedium,
          ),
        );
      }
      return const SkeletonCardList(count: 5);
    }
    if (data.items.isEmpty) {
      final dong = ref.watch(currentLocationProvider).dongName;
      final radiusKm = ref.watch(locationRadiusProvider);
      final radiusLabel = radiusKm == radiusKm.roundToDouble()
          ? '${radiusKm.toInt()}'
          : '$radiusKm';
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 80, 24, 0),
        child: Column(
          children: [
            const Text(
              '검색 결과가 없습니다.',
              key: ValueKey('search-empty'),
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '일반 글은 $dong 근처 ${radiusLabel}km, 축제·공공 정보는 반경 없이 검색했습니다.',
              key: const ValueKey('search-empty-scope'),
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
          ],
        ),
      );
    }

    final items = data.items;
    final showFooter =
        data.hasMore || data.isLoadingMore || data.loadMoreFailed;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        if (metrics.pixels < metrics.maxScrollExtent - 240) return false;
        // After a failed page, wait for a new drag so the same fling does
        // not hammer the next page. Tapping the footer also retries.
        if (data.loadMoreFailed &&
            (notification is! ScrollStartNotification ||
                notification.dragDetails == null)) {
          return false;
        }
        ref.read(searchResultsProvider.notifier).loadMore();
        return false;
      },
      child: ListView.separated(
        key: const ValueKey('search-results'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: items.length + (showFooter ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index >= items.length) {
            if (data.loadMoreFailed && !data.isLoadingMore) {
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: GestureDetector(
                  key: const ValueKey('search-load-more-error'),
                  onTap: () =>
                      ref.read(searchResultsProvider.notifier).loadMore(),
                  child: const Text(
                    '더 불러오지 못했어요.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium,
                  ),
                ),
              );
            }
            return const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          final item = items[index];
          return FeedCardItem(
            item: item,
            onTap: () => context.push(RouteNames.feedDetail, extra: item),
            onFavoriteToggle: () => toggleFeedLike(context, ref, item.id),
          );
        },
      ),
    );
  }
}
