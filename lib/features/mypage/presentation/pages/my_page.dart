import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes/route_names.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/push/push_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/external_url.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/domain/models/auth_user.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../feed/domain/models/feed_item.dart';
import '../../../feed/presentation/feed_actions.dart';
import '../../../location/presentation/widgets/location_select_modal.dart';
import '../providers/my_feeds_provider.dart';
import '../widgets/my_feed_tile.dart';

/// 마이플랫: 프로필 · 카테고리/상태 칩 · 내 글 · 하단 약관/로그아웃.
class MyPage extends ConsumerWidget {
  const MyPage({super.key});

  static const _categoryChips = <FeedCategory>[
    FeedCategory.all,
    FeedCategory.housing,
    FeedCategory.job,
    FeedCategory.community,
    FeedCategory.market,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authAsync = ref.watch(authProvider);
    final user = authAsync.value;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('마이플랫')),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            AppCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: AppColors.primaryContainer,
                  child: Icon(Icons.person, color: AppColors.primary),
                ),
                title: Text(
                  authAsync.isLoading ? '불러오는 중…' : '게스트',
                  style: AppTypography.titleMedium,
                ),
                subtitle: Text(
                  '로그인하고 동네 이웃과 거래해 보세요.',
                  style: AppTypography.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: '로그인 / 회원가입',
              onPressed: () => context.push(RouteNames.login),
            ),
            const SizedBox(height: AppSpacing.xl),
            const _FooterSection(showAccountActions: false),
          ],
        ),
      );
    }

    final feedsAsync = ref.watch(myFeedsProvider);
    final filteredAsync = ref.watch(filteredMyFeedsProvider);
    final query = ref.watch(myFeedsQueryProvider);
    final allItems = feedsAsync.value ?? const <FeedItem>[];
    final counts = myFeedsCategoryCounts(allItems);

    return Scaffold(
      appBar: AppBar(title: const Text('마이플랫')),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => ref.refresh(myFeedsProvider.future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _ProfileHeader(
                user: user,
                postCount: allItems.length,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Text(
                  '내 글',
                  key: const ValueKey('tab-my-feeds'),
                  style: AppTypography.titleMedium,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  children: [
                    for (final cat in _categoryChips) ...[
                      ChoiceChip(
                        key: ValueKey('my-cat-${cat.name}'),
                        label: Text(
                          counts[cat] == null || counts[cat] == 0
                              ? cat.label
                              : '${cat.label} ${counts[cat]}',
                        ),
                        selected: query.category == cat,
                        showCheckmark: false,
                        selectedColor: AppColors.primary,
                        labelStyle: AppTypography.badgeText.copyWith(
                          color: query.category == cat
                              ? Colors.white
                              : AppColors.textSecondary,
                        ),
                        onSelected: (_) {
                          ref.read(myFeedsQueryProvider.notifier).state =
                              query.copyWith(
                            category: cat,
                            status: MyFeedsStatusBucket.all,
                          );
                        },
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final bucket in MyFeedsStatusBucket.values)
                      ChoiceChip(
                        // Keep legacy keys for integration tests.
                        key: ValueKey(switch (bucket) {
                          MyFeedsStatusBucket.all => 'my-filter-all',
                          MyFeedsStatusBucket.active => 'my-filter-selling',
                          MyFeedsStatusBucket.completed =>
                            'my-filter-completed',
                        }),
                        label: Text(
                          myFeedsStatusChipLabel(query.category, bucket),
                        ),
                        selected: query.status == bucket,
                        showCheckmark: false,
                        selectedColor: AppColors.textPrimary,
                        labelStyle: AppTypography.badgeText.copyWith(
                          color: query.status == bucket
                              ? Colors.white
                              : AppColors.textSecondary,
                        ),
                        onSelected: (_) {
                          ref.read(myFeedsQueryProvider.notifier).state =
                              query.copyWith(status: bucket);
                        },
                      ),
                  ],
                ),
              ),
            ),
            ..._feedSlivers(context, ref, filteredAsync),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: AppSpacing.lg),
                child: Divider(height: 1, color: AppColors.divider),
              ),
            ),
            const SliverToBoxAdapter(
              child: _FooterSection(showAccountActions: true),
            ),
            // Clear of shell bottom nav + version caption.
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }

  static List<Widget> _feedSlivers(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<FeedItem>> filteredAsync,
  ) {
    final items = filteredAsync.value;
    if (items == null) {
      if (filteredAsync.hasError) {
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                filteredAsync.error is ApiException
                    ? (filteredAsync.error as ApiException).message
                    : '목록을 불러오지 못했어요.',
                textAlign: TextAlign.center,
                style: AppTypography.bodyMedium,
              ),
            ),
          ),
        ];
      }
      return [
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      ];
    }
    if (items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xl,
            ),
            child: Text(
              '아직 작성한 글이 없어요.\n동네 이웃에게 첫 글을 올려 보세요.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
          ),
        ),
      ];
    }
    return [
      SliverList.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: AppColors.divider),
        itemBuilder: (context, index) {
          final item = items[index];
          return MyFeedTile(
            key: ValueKey('my-feed-${item.id}'),
            item: item,
            onTap: () => context.push(RouteNames.feedDetail, extra: item),
            trailing: _MyFeedActions(item: item),
          );
        },
      ),
    ];
  }
}

class _ProfileHeader extends ConsumerWidget {
  const _ProfileHeader({
    required this.user,
    required this.postCount,
  });

  final AuthUser user;
  final int postCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avatar = user.profileImage;
    final dong = user.primaryLocation?.dongName;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            CircleAvatar(
              key: ValueKey('profile-avatar-${avatar ?? 'none'}'),
              radius: 28,
              backgroundColor: AppColors.primaryContainer,
              backgroundImage:
                  avatar == null ? null : CachedNetworkImageProvider(avatar),
              child: avatar == null
                  ? const Icon(Icons.person, color: AppColors.primary)
                  : null,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.nickname,
                    key: const ValueKey('profile-nickname'),
                    style: AppTypography.header2,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dong ?? '대표 동네를 설정해 주세요',
                    key: const ValueKey('profile-dong'),
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '작성글 $postCount',
                    key: const ValueKey('profile-post-count'),
                    style: AppTypography.caption,
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextButton(
                  key: const ValueKey('profile-edit'),
                  onPressed: () => context.push(RouteNames.profileEdit),
                  child: Text(
                    '프로필 수정',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('profile-change-dong'),
                  onPressed: () => showLocationSelectModal(context),
                  child: Text(
                    '동네 변경',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MyFeedActions extends ConsumerWidget {
  const _MyFeedActions({required this.item});

  final FeedItem item;

  static String? _editRoute(FeedCategory category) => switch (category) {
        FeedCategory.housing => RouteNames.postCreateRealEstate,
        FeedCategory.job => RouteNames.postCreateJob,
        FeedCategory.market => RouteNames.postCreateGeneral,
        FeedCategory.community => RouteNames.postCreateCommunity,
        FeedCategory.all => null,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editRoute = _editRoute(item.category);
    return PopupMenuButton<String>(
      key: ValueKey('my-status-${item.id}'),
      tooltip: '글 관리',
      icon: const Icon(Icons.more_vert, color: AppColors.textSecondary),
      onSelected: (action) async {
        switch (action) {
          case 'status':
            final status = await showTradeStatusSheet(
              context,
              item.tradeStatus,
              category: item.category,
            );
            if (status == null || !context.mounted) return;
            await changeTradeStatus(context, ref, item, status);
          case 'edit':
            if (editRoute == null) return;
            await context.push<FeedItem>(editRoute, extra: item);
          case 'delete':
            await deleteFeedWithConfirm(context, ref, item);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          key: ValueKey('my-menu-status'),
          value: 'status',
          child: Text('상태 변경'),
        ),
        if (editRoute != null)
          const PopupMenuItem(
            key: ValueKey('my-menu-edit'),
            value: 'edit',
            child: Text('수정'),
          ),
        const PopupMenuItem(
          key: ValueKey('my-menu-delete'),
          value: 'delete',
          child: Text('삭제', style: TextStyle(color: AppColors.error)),
        ),
      ],
    );
  }
}

/// Public for guests too (`GET /notices` needs no login).
class _NoticesMenuTile extends StatelessWidget {
  const _NoticesMenuTile();

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: const ValueKey('menu-notices'),
      dense: true,
      leading: const Icon(
        Icons.campaign_outlined,
        color: AppColors.iconMuted,
      ),
      title: Text('공지사항', style: AppTypography.bodyLarge),
      trailing: const Icon(Icons.chevron_right, color: AppColors.textHint),
      onTap: () => context.push(RouteNames.notices),
    );
  }
}

class _LegalLinksSection extends ConsumerWidget {
  const _LegalLinksSection();

  static const _links = [
    (
      key: 'legal-terms',
      label: '서비스 이용약관',
      url: 'https://flatmate.kr/terms',
    ),
    (
      key: 'legal-privacy',
      label: '개인정보처리방침',
      url: 'https://flatmate.kr/privacy',
    ),
    (
      key: 'legal-location',
      label: '위치기반서비스 이용약관',
      url: 'https://flatmate.kr/location-terms',
    ),
  ];

  Future<void> _open(BuildContext context, WidgetRef ref, String url) async {
    final ok = await ref.read(externalUrlLauncherProvider)(Uri.parse(url));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('링크를 열 수 없어요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        for (final link in _links)
          ListTile(
            key: ValueKey(link.key),
            dense: true,
            leading: const Icon(
              Icons.description_outlined,
              color: AppColors.iconMuted,
            ),
            title: Text(link.label, style: AppTypography.bodyLarge),
            trailing: const Icon(
              Icons.open_in_new,
              size: 18,
              color: AppColors.textHint,
            ),
            onTap: () => _open(context, ref, link.url),
          ),
      ],
    );
  }
}

class _FooterSection extends ConsumerWidget {
  const _FooterSection({required this.showAccountActions});

  final bool showAccountActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        const _NoticesMenuTile(),
        if (showAccountActions)
          ListTile(
            key: const ValueKey('menu-blocked-users'),
            dense: true,
            leading: const Icon(Icons.block, color: AppColors.iconMuted),
            title: Text('차단 사용자 관리', style: AppTypography.bodyLarge),
            trailing: const Icon(
              Icons.chevron_right,
              color: AppColors.textHint,
            ),
            onTap: () => context.push(RouteNames.blockedUsers),
          ),
        const _LegalLinksSection(),
        if (showAccountActions)
          SwitchListTile(
            key: const ValueKey('mypage-push-toggle'),
            dense: true,
            secondary: const Icon(
              Icons.notifications_none,
              color: AppColors.iconMuted,
            ),
            title: Text('푸시 알림', style: AppTypography.bodyLarge),
            activeThumbColor: AppColors.primary,
            value: ref.watch(pushEnabledProvider),
            onChanged: (enabled) async {
              final ok = await ref
                  .read(pushControllerProvider.notifier)
                  .setEnabled(enabled);
              if (ok || !context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('기기 설정에서 알림을 허용해 주세요.')),
              );
            },
          ),
        if (showAccountActions)
          ListTile(
            key: const ValueKey('menu-logout'),
            dense: true,
            leading: const Icon(Icons.logout, color: AppColors.iconMuted),
            title: Text('로그아웃', style: AppTypography.bodyLarge),
            onTap: () async {
              await ref.read(authProvider.notifier).logout();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('로그아웃되었습니다.')),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              final label = info == null
                  ? ''
                  : '앱 버전 ${info.version}+${info.buildNumber}';
              return Text(
                label,
                key: const ValueKey('app-version'),
                style: AppTypography.caption.copyWith(
                  color: AppColors.textHint,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
