import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../core/network/api_exception.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../feed/domain/models/feed_item.dart';
import '../../../feed/presentation/providers/feed_provider.dart';

/// 2단 상태 칩: 진행/완료 계열 (예약중은 진행에 포함).
enum MyFeedsStatusBucket {
  all,
  active,
  completed,
}

/// 마이플랫 내 글 필터 (카테고리 + 상태).
class MyFeedsQuery {
  const MyFeedsQuery({
    this.category = FeedCategory.all,
    this.status = MyFeedsStatusBucket.all,
  });

  final FeedCategory category;
  final MyFeedsStatusBucket status;

  MyFeedsQuery copyWith({
    FeedCategory? category,
    MyFeedsStatusBucket? status,
  }) =>
      MyFeedsQuery(
        category: category ?? this.category,
        status: status ?? this.status,
      );

  @override
  bool operator ==(Object other) =>
      other is MyFeedsQuery &&
      other.category == category &&
      other.status == status;

  @override
  int get hashCode => Object.hash(category, status);
}

/// Category-aware labels for [MyFeedsStatusBucket] chips.
String myFeedsStatusChipLabel(FeedCategory category, MyFeedsStatusBucket bucket) {
  return switch ((category, bucket)) {
    (_, MyFeedsStatusBucket.all) => '전체',
    (FeedCategory.housing || FeedCategory.job, MyFeedsStatusBucket.active) =>
      '모집중',
    (FeedCategory.housing || FeedCategory.job, MyFeedsStatusBucket.completed) =>
      '모집완료',
    (FeedCategory.market, MyFeedsStatusBucket.active) => '나눔중',
    (FeedCategory.market, MyFeedsStatusBucket.completed) => '나눔완료',
    (FeedCategory.community, MyFeedsStatusBucket.active) => '게시중',
    (FeedCategory.community, MyFeedsStatusBucket.completed) => '종료',
    (_, MyFeedsStatusBucket.active) => '진행중',
    (_, MyFeedsStatusBucket.completed) => '완료',
  };
}

/// Labels for TradeStatus picker / snackbars on a post of [category].
String tradeStatusLabelFor(FeedCategory category, TradeStatus status) {
  return switch ((category, status)) {
    (FeedCategory.housing || FeedCategory.job, TradeStatus.selling) => '모집중',
    (FeedCategory.housing || FeedCategory.job, TradeStatus.reserved) => '예약중',
    (FeedCategory.housing || FeedCategory.job, TradeStatus.completed) => '모집완료',
    (FeedCategory.market, TradeStatus.selling) => '나눔중',
    (FeedCategory.market, TradeStatus.reserved) => '예약중',
    (FeedCategory.market, TradeStatus.completed) => '나눔완료',
    (FeedCategory.community, TradeStatus.selling) => '게시중',
    (FeedCategory.community, TradeStatus.reserved) => '예약중',
    (FeedCategory.community, TradeStatus.completed) => '종료',
    (_, _) => status.label,
  };
}

bool _matchesStatus(FeedItem item, MyFeedsStatusBucket bucket) =>
    switch (bucket) {
      MyFeedsStatusBucket.all => true,
      MyFeedsStatusBucket.active => item.tradeStatus != TradeStatus.completed,
      MyFeedsStatusBucket.completed =>
        item.tradeStatus == TradeStatus.completed,
    };

bool _matchesCategory(FeedItem item, FeedCategory category) =>
    category == FeedCategory.all || item.category == category;

List<FeedItem> filterMyFeeds(List<FeedItem> items, MyFeedsQuery query) {
  final filtered = items
      .where(
        (e) =>
            _matchesCategory(e, query.category) &&
            _matchesStatus(e, query.status),
      )
      .toList()
    ..sort((a, b) => b.postedAt.compareTo(a.postedAt));
  return filtered;
}

Map<FeedCategory, int> myFeedsCategoryCounts(List<FeedItem> items) {
  final counts = {for (final c in FeedCategory.values) c: 0};
  for (final item in items) {
    counts[FeedCategory.all] = counts[FeedCategory.all]! + 1;
    counts[item.category] = (counts[item.category] ?? 0) + 1;
  }
  return counts;
}

final myFeedsQueryProvider =
    StateProvider<MyFeedsQuery>((ref) => const MyFeedsQuery());

/// Raw 내 글 목록 (`GET /users/me/feeds`). Category/status filtered in UI.
class MyFeedsNotifier extends AsyncNotifier<List<FeedItem>> {
  @override
  Future<List<FeedItem>> build() async {
    final userId = ref.watch(currentUserIdProvider);
    ref.watch(feedMutationTickProvider);
    if (userId == null) return const [];
    return ref.read(feedRepositoryProvider).getMyFeeds();
  }
}

final myFeedsProvider =
    AsyncNotifierProvider<MyFeedsNotifier, List<FeedItem>>(MyFeedsNotifier.new);

/// Filtered view of [myFeedsProvider] for the current [myFeedsQueryProvider].
final filteredMyFeedsProvider = Provider<AsyncValue<List<FeedItem>>>((ref) {
  final query = ref.watch(myFeedsQueryProvider);
  return ref.watch(myFeedsProvider).whenData((items) => filterMyFeeds(items, query));
});

/// 관심목록 (`GET /users/me/likes`).
class MyLikesNotifier extends AsyncNotifier<List<FeedItem>> {
  @override
  Future<List<FeedItem>> build() async {
    final userId = ref.watch(currentUserIdProvider);
    ref.watch(feedMutationTickProvider);
    if (userId == null) return const [];
    return ref.read(feedRepositoryProvider).getMyLikes();
  }

  /// Removes the row immediately; restores it if the unlike call fails.
  Future<void> unlike(FeedItem item) async {
    final before = state.value ?? const <FeedItem>[];
    state = AsyncData(before.where((e) => e.id != item.id).toList());
    try {
      final result = await ref
          .read(feedRepositoryProvider)
          .toggleLike(item.id, currentlyLiked: true);
      ref
          .read(favoriteItemProvider(item.id).notifier)
          .sync(isLiked: result.isLiked, likeCount: result.likeCount);
      ref.read(feedMutationTickProvider.notifier).state++;
    } on ApiException catch (e) {
      // An ended promotion is gone server-side: treat it as unliked.
      if (item.isPromotion && e.statusCode == 404) {
        ref
            .read(favoriteItemProvider(item.id).notifier)
            .sync(isLiked: false, likeCount: 0);
        ref.read(feedMutationTickProvider.notifier).state++;
        return;
      }
      state = AsyncData(before);
      rethrow;
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

final myLikesProvider =
    AsyncNotifierProvider<MyLikesNotifier, List<FeedItem>>(MyLikesNotifier.new);
